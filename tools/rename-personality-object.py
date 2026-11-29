#!/usr/bin/env python3
"""Drop a defined personality symbol so another archive can provide it.

libzeus_visual.a and FluidAudio's libtext_processing_rs.a both define
rust_eh_personality. A second global name for the visual copy avoids the
duplicate symbol and becomes a fourth compact-unwind personality. ld64 can
encode three. This leaves the name in place and turns every defined global
(and any defined local of that exact name) into an undefined external
reference. FluidAudio's definition is the one personality. Undefined
references of the same name stay on that name, so compact-unwind relocations
keep their symbol index and bind to the shared definition.

Embedded bitcode is cleared. llvm-nm prefers __LLVM,__bitcode and would still
report a defined symbol from that IR. Pure bitcode members are rewritten with
llvm-dis and llvm-as from ZEUS_LLVM_BIN: a definition becomes a declaration.
Members that do not carry the symbol are returned unchanged. Little-endian
Mach-O (CF FA ED FE) is read as 64-bit little-endian.
"""

import os
import subprocess
import sys
import tempfile
from pathlib import Path


BITCODE_MAGIC = b"BC\xc0\xde"
BITCODE_WRAPPER = (0x0B17C0DE).to_bytes(4, "little")

# Same-length renames. llvm-nm treats these section names as bitcode and then
# hides the native symbol table.
SECTION_RENAMES = {
    b".llvmbc": b".llvmbX",
    b".llvm.lto": b".llvm.zzz",
    b"__bitcode": b"__nobitcd",
}

N_STAB = 0xE0
N_TYPE = 0x0E
N_UNDF = 0x00
N_EXT = 0x01


def share_bytes(data, name):
    if data.startswith(b"\x7fELF"):
        return share_elf(bytearray(data), name)
    if data[:4] in (b"\xfe\xed\xfa\xcf", b"\xcf\xfa\xed\xfe", b"\xfe\xed\xfa\xce", b"\xce\xfa\xed\xfe"):
        return share_macho(bytearray(data), name)
    if data.startswith(BITCODE_MAGIC) or data.startswith(BITCODE_WRAPPER):
        return share_bitcode(data, name)
    return data


def share_bitcode(data, name):
    bindir = os.environ.get("ZEUS_LLVM_BIN", "")
    dis = _tool(bindir, "llvm-dis")
    assembler = _tool(bindir, "llvm-as")
    if dis is None or assembler is None:
        return None
    directory = Path(tempfile.mkdtemp(prefix="zeus-personality-bc-"))
    try:
        src = directory / "in.bc"
        ll = directory / "in.ll"
        out = directory / "out.bc"
        src.write_bytes(data)
        subprocess.run([dis, str(src), "-o", str(ll)], check=True, capture_output=True)
        text = ll.read_text(encoding="utf-8", errors="strict")
        shared = _share_ir(text, name.decode("utf-8"))
        if shared is None:
            return None
        ll.write_text(shared, encoding="utf-8")
        subprocess.run([assembler, str(ll), "-o", str(out)], check=True, capture_output=True)
        return out.read_bytes()
    except (OSError, subprocess.CalledProcessError, UnicodeError):
        return None
    finally:
        for child in directory.iterdir():
            child.unlink(missing_ok=True)
        directory.rmdir()


def _tool(bindir, name):
    if bindir:
        candidate = Path(bindir) / name
        if os.access(candidate, os.X_OK):
            return str(candidate)
    return None


def _share_ir(text, name):
    """Turn a definition of @name into a declaration. Calls stay."""
    token = "@" + name
    pieces = []
    index = 0
    while True:
        define_at = _find_word(text, "define", index)
        if define_at is None:
            pieces.append(text[index:])
            break
        brace = text.find("{", define_at)
        if brace < 0:
            return None
        if not _has_token(text[define_at:brace], token):
            pieces.append(text[index:define_at + len("define")])
            index = define_at + len("define")
            continue
        end = _match_brace(text, brace)
        if end < 0:
            return None
        declaration = "declare" + text[define_at + len("define"):brace].rstrip()
        pieces.append(text[index:define_at])
        pieces.append(declaration.strip() + "\n")
        index = end + 1
    return "".join(pieces)


def _find_word(text, word, index):
    while True:
        found = text.find(word, index)
        if found < 0:
            return None
        before = text[found - 1] if found else ""
        after = text[found + len(word)] if found + len(word) < len(text) else ""
        if _ir_boundary(before) and _ir_boundary(after):
            return found
        index = found + len(word)


def _has_token(text, token):
    index = 0
    while True:
        found = text.find(token, index)
        if found < 0:
            return False
        before = text[found - 1] if found else ""
        after = text[found + len(token)] if found + len(token) < len(text) else ""
        if _ir_boundary(before) and _ir_boundary(after):
            return True
        index = found + len(token)


def _match_brace(text, open_at):
    depth = 0
    index = open_at
    while index < len(text):
        char = text[index]
        if char == '"':
            index += 1
            while index < len(text) and text[index] != '"':
                if text[index] == "\\":
                    index += 2
                    continue
                index += 1
            index += 1
            continue
        if char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
            if depth == 0:
                return index
        index += 1
    return -1


def _ir_boundary(char):
    return char == "" or char not in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_$."


def _u(data, offset, size, endian):
    return int.from_bytes(data[offset:offset + size], endian)


def _p(data, offset, value, size, endian):
    data[offset:offset + size] = value.to_bytes(size, endian)


def share_elf(data, name):
    if data[4] not in (1, 2) or data[5] not in (1, 2):
        return bytes(data)
    original = bytes(data)
    elf64 = data[4] == 2
    endian = "little" if data[5] == 1 else "big"
    if elf64:
        e_shoff = _u(data, 40, 8, endian)
        e_shentsize = _u(data, 58, 2, endian)
        e_shnum = _u(data, 60, 2, endian)
        e_shstrndx = _u(data, 62, 2, endian)
        sh_offset_at, sh_size_at, sh_link_at = 24, 32, 40
        sh_offset_size = sh_size_size = 8
        sym_size = 24
        shndx_at, info_at, value_at, value_size = 6, 4, 8, 8
        size_at = 16
    else:
        e_shoff = _u(data, 32, 4, endian)
        e_shentsize = _u(data, 46, 2, endian)
        e_shnum = _u(data, 48, 2, endian)
        e_shstrndx = _u(data, 50, 2, endian)
        sh_offset_at, sh_size_at, sh_link_at = 16, 20, 24
        sh_offset_size = sh_size_size = 4
        sym_size = 16
        shndx_at, info_at, value_at, value_size = 14, 12, 4, 4
        size_at = 8
    if e_shentsize < 40 or e_shnum == 0 or e_shstrndx >= e_shnum:
        return original

    def header_at(index):
        return e_shoff + index * e_shentsize

    def section_span(index):
        base = header_at(index)
        return _u(data, base + sh_offset_at, sh_offset_size, endian), _u(data, base + sh_size_at, sh_size_size, endian)

    str_off, str_size = section_span(e_shstrndx)
    if str_off + str_size > len(data):
        return original
    shstr = data[str_off:str_off + str_size]
    bitcode = []
    mentioned = False
    for index in range(e_shnum):
        name_at = _u(data, header_at(index), 4, endian)
        if _cstr(shstr, name_at) not in (b".llvmbc", b".llvm.lto"):
            continue
        if _u(data, header_at(index) + 4, 4, endian) == 8:  # SHT_NOBITS has no file bytes
            continue
        body_off, body_size = section_span(index)
        if body_size <= 0 or body_off + body_size > len(data):
            continue
        bitcode.append((body_off, body_size))
        if name in data[body_off:body_off + body_size]:
            mentioned = True

    defined = []
    for index in range(e_shnum):
        base = header_at(index)
        if _u(data, base + 4, 4, endian) not in (2, 11):  # SHT_SYMTAB, SHT_DYNSYM
            continue
        link = _u(data, base + sh_link_at, 4, endian)
        if link >= e_shnum:
            continue
        tab_off, tab_size = section_span(link)
        if tab_off + tab_size > len(data):
            continue
        old_tab = bytes(data[tab_off:tab_off + tab_size])
        sym_off, sym_bytes = section_span(index)
        if sym_size == 0 or sym_off + sym_bytes > len(data):
            continue
        for number in range(sym_bytes // sym_size):
            at = sym_off + number * sym_size
            if _cstr(old_tab, _u(data, at, 4, endian)) != name:
                continue
            if _u(data, at + shndx_at, 2, endian) == 0:
                continue
            defined.append(at)

    if not defined and not mentioned:
        return original
    for body_off, body_size in bitcode:
        data[body_off:body_off + body_size] = b"\x00" * body_size
    _rename_exact_strings(data, str_off, str_size, SECTION_RENAMES)
    for at in defined:
        # STB_GLOBAL / STT_NOTYPE, default visibility, SHN_UNDEF.
        # A hidden undefined symbol would not bind to FluidAudio's definition.
        data[at + info_at] = 0x10
        if elf64:
            data[at + 5] = 0
        else:
            data[at + 13] = 0
        _p(data, at + shndx_at, 0, 2, endian)
        _p(data, at + value_at, 0, value_size, endian)
        _p(data, at + size_at, 0, value_size, endian)
    return bytes(data)


def _macho_class(magic):
    # MH_CIGAM_64 / MH_MAGIC_64 / MH_CIGAM / MH_MAGIC. Little-endian Mach-O,
    # which is what clang and rustc write for arm64 macOS, starts CF FA ED FE.
    # The FE ED FA CF byte string is the big-endian 64-bit magic, not that file.
    if magic == b"\xcf\xfa\xed\xfe":
        return True, "little", 32
    if magic == b"\xfe\xed\xfa\xcf":
        return True, "big", 32
    if magic == b"\xce\xfa\xed\xfe":
        return False, "little", 28
    if magic == b"\xfe\xed\xfa\xce":
        return False, "big", 28
    return None


def share_macho(data, name):
    layout = _macho_class(data[:4])
    if layout is None:
        return bytes(data)
    wide, endian, header = layout
    original = bytes(data)
    if header + 8 > len(data):
        return original
    ncmds = _u(data, 16, 4, endian)
    sizeofcmds = _u(data, 20, 4, endian)
    commands_end = header + sizeofcmds
    if sizeofcmds < 8 or commands_end > len(data) or ncmds > 4096:
        return original
    cursor = header
    sym = None
    segments = []
    for _ in range(ncmds):
        if cursor + 8 > commands_end:
            return original
        cmd = _u(data, cursor, 4, endian)
        cmdsize = _u(data, cursor + 4, 4, endian)
        if cmdsize < 8 or cursor + cmdsize > commands_end:
            return original
        if cmd == 0x2 and cmdsize >= 24:  # LC_SYMTAB
            sym = {
                "at": cursor,
                "symoff": _u(data, cursor + 8, 4, endian),
                "nsyms": _u(data, cursor + 12, 4, endian),
                "stroff": _u(data, cursor + 16, 4, endian),
                "strsize": _u(data, cursor + 20, 4, endian),
            }
        elif cmd in (0x1, 0x19):
            segments.append((cursor, cmd))
        cursor += cmdsize
    if cursor != commands_end:
        return original
    defined = []
    old_tab = b""
    if sym is not None:
        nlist = 16 if wide else 12
        sym_end = sym["symoff"] + sym["nsyms"] * nlist
        str_end = sym["stroff"] + sym["strsize"]
        if sym["nsyms"] > 1_000_000 or sym_end > len(data) or str_end > len(data) or sym["stroff"] < 0:
            return original
        old_tab = bytes(data[sym["stroff"]:str_end])
        for number in range(sym["nsyms"]):
            at = sym["symoff"] + number * nlist
            if _cstr(old_tab, _u(data, at, 4, endian)) != name:
                continue
            n_type = data[at + 4]
            if n_type & N_STAB:
                continue
            if (n_type & N_TYPE) == N_UNDF:
                continue
            defined.append(at)
    bitcode = _macho_bitcode_ranges(data, segments, endian, commands_end)
    mentioned = any(_range_has(data, start, size, name) for start, size in bitcode)
    if not defined and not mentioned:
        return original
    for start, size in bitcode:
        if sym and _overlaps(start, size, sym["symoff"], sym["nsyms"] * (16 if wide else 12)):
            continue
        if sym and _overlaps(start, size, sym["stroff"], sym["strsize"]):
            continue
        data[start:start + size] = b"\x00" * size
    for seg_at, cmd in segments:
        _rename_macho_bitcode(data, seg_at, cmd, endian)
    value_size = 8 if wide else 4
    for at in defined:
        # N_EXT|N_UNDF. The symbol index stays, so relocations still name it.
        data[at + 4] = N_EXT
        data[at + 5] = 0
        _p(data, at + 6, 0, 2, endian)
        _p(data, at + 8, 0, value_size, endian)
    if data[:4] != original[:4]:
        return original
    return bytes(data)


def _overlaps(start, size, other, other_size):
    if size <= 0 or other_size <= 0:
        return False
    return start < other + other_size and other < start + size


def _range_has(data, start, size, needle):
    if size <= 0 or start < 0 or start + size > len(data):
        return False
    return needle in data[start:start + size]


def _macho_bitcode_ranges(data, segments, endian, commands_end):
    ranges = []
    for cursor, cmd in segments:
        for sect_at, section_size, wide in _macho_sections(data, cursor, cmd, endian):
            sectname = bytes(data[sect_at:sect_at + 16]).split(b"\x00", 1)[0]
            segname = bytes(data[sect_at + 16:sect_at + 32]).split(b"\x00", 1)[0]
            if not (segname == b"__LLVM" and sectname in SECTION_RENAMES):
                continue
            if wide:
                size = _u(data, sect_at + 40, 8, endian)
                offset = _u(data, sect_at + 48, 4, endian)
            else:
                size = _u(data, sect_at + 36, 4, endian)
                offset = _u(data, sect_at + 40, 4, endian)
            if size <= 0 or offset < commands_end or offset + size > len(data):
                continue
            ranges.append((offset, size))
    return ranges


def _macho_sections(data, cursor, cmd, endian):
    if cmd == 0x19:
        if cursor + 72 > len(data):
            return
        nsects = _u(data, cursor + 64, 4, endian)
        section_size = 80
        sect_at = cursor + 72
        wide = True
    else:
        if cursor + 56 > len(data):
            return
        nsects = _u(data, cursor + 48, 4, endian)
        section_size = 68
        sect_at = cursor + 56
        wide = False
    if nsects > 256:
        return
    for _ in range(nsects):
        if sect_at + section_size > len(data):
            return
        yield sect_at, section_size, wide
        sect_at += section_size


def _rename_macho_bitcode(data, cursor, cmd, endian):
    for sect_at, _section_size, _wide in _macho_sections(data, cursor, cmd, endian):
        sectname = bytes(data[sect_at:sect_at + 16]).split(b"\x00", 1)[0]
        segname = bytes(data[sect_at + 16:sect_at + 32]).split(b"\x00", 1)[0]
        if segname == b"__LLVM" and sectname in SECTION_RENAMES:
            renamed = SECTION_RENAMES[sectname]
            data[sect_at:sect_at + 16] = renamed + b"\x00" * (16 - len(renamed))


def _rename_exact_strings(data, start, size, mapping):
    if start + size > len(data):
        return
    for old, new in mapping.items():
        if len(old) != len(new):
            continue
        needle = old + b"\x00"
        offset = start
        end = start + size
        while offset < end:
            found = data.find(needle, offset, end)
            if found < 0:
                break
            if found == start or data[found - 1] == 0:
                data[found:found + len(old)] = new
            offset = found + len(needle)


def _cstr(buf, offset):
    if offset < 0 or offset >= len(buf):
        return b""
    end = buf.find(b"\x00", offset)
    if end < 0:
        return buf[offset:]
    return buf[offset:end]


def main(argv):
    if len(argv) != 5 or argv[1] != "--share":
        print("usage: rename-personality-object.py --share SYMBOL INPUT OUTPUT", file=sys.stderr)
        return 2
    symbol, src, dest = argv[2:]
    try:
        rewritten = share_bytes(Path(src).read_bytes(), symbol.encode("utf-8"))
    except (OSError, ValueError) as exc:
        print(f"rename-personality-object: {exc}", file=sys.stderr)
        return 1
    if rewritten is None:
        print("rename-personality-object: bitcode member needs llvm-dis and llvm-as beside llvm-objcopy", file=sys.stderr)
        return 1
    Path(dest).write_bytes(rewritten)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

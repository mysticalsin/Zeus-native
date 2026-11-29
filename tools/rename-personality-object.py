#!/usr/bin/env python3
"""Rename one personality symbol inside a single object file.

llvm-objcopy --redefine-sym can exit 0 while llvm-nm still prints
`---------------- T _rust_eh_personality`. That dashed address is LLVM IR.
On a Mach-O member the IR lives in `__LLVM,__bitcode`, and llvm-nm prefers it
over the native symbol table. A native redefine then never shows up.

This rewrites the native symbol table when the old name is still there, and
renames embedded bitcode sections so the native names are what llvm-nm prints.
Undefined references of the same symbol move with the definition. N_EXT is left
set so the renamed definition stays linkable. Members that do not contain the
symbol are returned unchanged. Little-endian Mach-O (CF FA ED FE, the arm64
macOS object clang and rustc write) is read as 64-bit little-endian. Pure
bitcode members are renamed with llvm-dis and llvm-as from the same directory
as llvm-objcopy when those tools exist (ZEUS_LLVM_BIN).
"""

import os
import subprocess
import sys
import tempfile
from pathlib import Path


BITCODE_MAGIC = b"BC\xc0\xde"
BITCODE_WRAPPER = (0x0B17C0DE).to_bytes(4, "little")

# Same-length renames. llvm-nm treats these section names as bitcode and then
# hides the native symbol that objcopy already rewrote.
SECTION_RENAMES = {
    b".llvmbc": b".llvmbX",
    b".llvm.lto": b".llvm.zzz",
    b"__bitcode": b"__nobitcd",
}


def rewrite_bytes(data, old, new):
    if data.startswith(b"\x7fELF"):
        return rewrite_elf(bytearray(data), old, new)
    if data[:4] in (b"\xfe\xed\xfa\xcf", b"\xcf\xfa\xed\xfe", b"\xfe\xed\xfa\xce", b"\xce\xfa\xed\xfe"):
        return rewrite_macho(bytearray(data), old, new)
    if data.startswith(BITCODE_MAGIC) or data.startswith(BITCODE_WRAPPER):
        return rewrite_bitcode(data, old, new)
    return data


def rewrite_bitcode(data, old, new):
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
        ll.write_text(_rename_ir(text, old.decode("utf-8"), new.decode("utf-8")), encoding="utf-8")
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


def _rename_ir(text, old, new):
    pieces = []
    index = 0
    while True:
        found = text.find(old, index)
        if found < 0:
            pieces.append(text[index:])
            break
        before = text[found - 1] if found else ""
        after = text[found + len(old)] if found + len(old) < len(text) else ""
        if _ir_boundary(before) and _ir_boundary(after):
            pieces.append(text[index:found])
            pieces.append(new)
        else:
            pieces.append(text[index:found + len(old)])
        index = found + len(old)
    return "".join(pieces)


def _ir_boundary(char):
    return char == "" or char not in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_$."


def _u(data, offset, size, endian):
    return int.from_bytes(data[offset:offset + size], endian)


def _p(data, offset, value, size, endian):
    data[offset:offset + size] = value.to_bytes(size, endian)


def rewrite_elf(data, old, new):
    if data[4] not in (1, 2) or data[5] not in (1, 2):
        return bytes(data)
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
    else:
        e_shoff = _u(data, 32, 4, endian)
        e_shentsize = _u(data, 46, 2, endian)
        e_shnum = _u(data, 48, 2, endian)
        e_shstrndx = _u(data, 50, 2, endian)
        sh_offset_at, sh_size_at, sh_link_at = 16, 20, 24
        sh_offset_size = sh_size_size = 4
        sym_size = 16
    if e_shentsize < 40 or e_shnum == 0 or e_shstrndx >= e_shnum:
        return bytes(data)

    def header_at(index):
        return e_shoff + index * e_shentsize

    def section_span(index):
        base = header_at(index)
        return _u(data, base + sh_offset_at, sh_offset_size, endian), _u(data, base + sh_size_at, sh_size_size, endian)

    str_off, str_size = section_span(e_shstrndx)
    for index in range(e_shnum):
        name_at = _u(data, header_at(index), 4, endian)
        if _cstr(data[str_off:str_off + str_size], name_at) not in (b".llvmbc", b".llvm.lto"):
            continue
        if _u(data, header_at(index) + 4, 4, endian) == 8:  # SHT_NOBITS has no file bytes
            continue
        body_off, body_size = section_span(index)
        if body_size and body_off + body_size <= len(data):
            data[body_off:body_off + body_size] = b"\x00" * body_size
    _rename_exact_strings(data, str_off, str_size, SECTION_RENAMES)

    symtabs = []
    for index in range(e_shnum):
        base = header_at(index)
        sh_type = _u(data, base + 4, 4, endian)
        if sh_type in (2, 11):  # SHT_SYMTAB, SHT_DYNSYM
            symtabs.append(index)

    groups = {}
    for index in symtabs:
        link = _u(data, header_at(index) + sh_link_at, 4, endian)
        groups.setdefault(link, []).append(index)

    for str_index, users in groups.items():
        if str_index >= e_shnum:
            continue
        tab_off, tab_size = section_span(str_index)
        if tab_off + tab_size > len(data):
            continue
        old_tab = bytes(data[tab_off:tab_off + tab_size])
        records = []
        matched = False
        for index in users:
            sym_off, sym_bytes = section_span(index)
            count = sym_bytes // sym_size if sym_size else 0
            for number in range(count):
                at = sym_off + number * sym_size
                st_name = _u(data, at, 4, endian)
                records.append((at, st_name))
                if _cstr(old_tab, st_name) == old:
                    matched = True
        if not matched:
            continue
        rebuilt, mapping = _rebuild_strtab(old_tab, old, new, [st_name for _, st_name in records])
        new_off = len(data)
        data.extend(rebuilt)
        base = header_at(str_index)
        _p(data, base + sh_offset_at, new_off, sh_offset_size, endian)
        _p(data, base + sh_size_at, len(rebuilt), sh_size_size, endian)
        for at, st_name in records:
            mapped = mapping.get(st_name)
            if mapped is None:
                extra = _cstr(old_tab, st_name)
                if extra == old:
                    extra = new
                mapped = len(data) - new_off
                addition = extra + b"\x00"
                data.extend(addition)
                grown = _u(data, base + sh_size_at, sh_size_size, endian) + len(addition)
                _p(data, base + sh_size_at, grown, sh_size_size, endian)
            _p(data, at, mapped, 4, endian)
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


def rewrite_macho(data, old, new):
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
    records = []
    old_tab = b""
    matched = False
    if sym is not None:
        nlist = 16 if wide else 12
        sym_end = sym["symoff"] + sym["nsyms"] * nlist
        str_end = sym["stroff"] + sym["strsize"]
        if sym["nsyms"] > 1_000_000 or sym_end > len(data) or str_end > len(data) or sym["stroff"] < 0:
            return original
        old_tab = bytes(data[sym["stroff"]:str_end])
        for number in range(sym["nsyms"]):
            at = sym["symoff"] + number * nlist
            st_name = _u(data, at, 4, endian)
            records.append((at, st_name))
            if _cstr(old_tab, st_name) == old:
                matched = True
    bitcode = _macho_bitcode_ranges(data, segments, endian, commands_end)
    mentioned = any(_range_has(data, start, size, old) for start, size in bitcode)
    # A member that does not carry this symbol stays byte-for-byte.
    if not matched and not mentioned:
        return original
    for start, size in bitcode:
        if _overlaps(start, size, sym["symoff"] if sym else 0, (sym["nsyms"] * (16 if wide else 12)) if sym else 0):
            continue
        if sym and _overlaps(start, size, sym["stroff"], sym["strsize"]):
            continue
        data[start:start + size] = b"\x00" * size
    for cursor, cmd in segments:
        _rename_macho_bitcode(data, cursor, cmd, endian)
    if not matched:
        if data[:4] != original[:4]:
            return original
        return bytes(data)
    rebuilt, mapping = _rebuild_strtab(old_tab, old, new, [st_name for _, st_name in records])
    new_off = len(data)
    data.extend(rebuilt)
    _p(data, sym["at"] + 16, new_off, 4, endian)
    _p(data, sym["at"] + 20, len(rebuilt), 4, endian)
    for at, st_name in records:
        mapped = mapping.get(st_name)
        if mapped is None:
            mapped = 0
        _p(data, at, mapped, 4, endian)
    if data[:4] != original[:4]:
        return original
    str_end = new_off + len(rebuilt)
    sym_end = sym["symoff"] + sym["nsyms"] * (16 if wide else 12)
    if str_end > len(data) or sym_end > len(data):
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


def _rebuild_strtab(old_tab, old, new, points=()):
    # Rustc suffix-shares symbol names. st_name for rust_eh_personality can
    # point into the tail of .rela.rodata.rust_eh_personality. Every symbol
    # offset has to be its own string, or that tail stays on the old name.
    starts = []
    seen = set()
    index = 0
    while index < len(old_tab):
        starts.append(index)
        seen.add(index)
        end = old_tab.find(b"\x00", index)
        if end < 0:
            break
        index = end + 1
    for point in points:
        if 0 <= point < len(old_tab) and point not in seen:
            starts.append(point)
            seen.add(point)
    mapping = {}
    out = bytearray()
    for index in starts:
        chunk = _cstr(old_tab, index)
        if chunk == old:
            chunk = new
        mapping[index] = len(out)
        out += chunk + b"\x00"
    if not out:
        out = bytearray(b"\x00")
        mapping[0] = 0
    return bytes(out), mapping


def main(argv):
    if len(argv) != 5:
        print("usage: rename-personality-object.py OLD NEW INPUT OUTPUT", file=sys.stderr)
        return 2
    old, new, src, dest = argv[1:]
    try:
        rewritten = rewrite_bytes(Path(src).read_bytes(), old.encode("utf-8"), new.encode("utf-8"))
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

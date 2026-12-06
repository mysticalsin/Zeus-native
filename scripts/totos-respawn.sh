#!/usr/bin/env bash
# After a Hydra merge, kill the scratch Zeus, rebuild the fetched origin/main
# tip, and respawn it. A smoke counts only when the new pid was not in the
# pre-kill set and its text inode is the binary just built.
#
#   bash scripts/totos-respawn.sh
#   bash scripts/totos-respawn.sh --tip <40-hex origin/main>
#
# The installed app under an Applications directory is never signalled. If that
# Zeus is running, the helper stops. It does not install, notarize, or cancel
# the tip-exact GitHub Actions app job. Soft digests are void. Exit 0 is a
# new-pid observation, not product acceptance. See docs/TOTOS-RESPAWN.md.
set -euo pipefail
umask 077

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
py="$repo/qa/closed-loop/totos_respawn.py"

usage() {
    cat <<'EOF'
usage: bash scripts/totos-respawn.sh [--tip <40-hex>] [--scratch <abs>] [--respawn-root <abs>] [--receipt <abs>]
       bash scripts/totos-respawn.sh --decide < observation.json
       bash scripts/totos-respawn.sh --soft-digest <ignored>

Rebuilds a detached scratch worktree at fetched origin/main, signals only
scratch Zeus pids under the respawn root, and writes a new-pid receipt.
Exit 0 means that pid and text inode matched. It is not product acceptance.
EOF
}

refuse() {
    local status="$1" reason="$2" exit_code="$3"
    shift 3
    exec python3 -I "$py" refuse --status "$status" --reason "$reason" --exit "$exit_code" "$@"
}

tip=""
scratch=""
root=""
receipt=""
decide=0
soft=""
while [ $# -gt 0 ]; do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        --decide) decide=1; shift ;;
        --soft-digest)
            shift
            [ $# -ge 1 ] || { usage >&2; exit 64; }
            soft="$1"
            shift
            ;;
        --tip|--scratch|--respawn-root|--receipt)
            flag="$1"
            shift
            [ $# -ge 1 ] || { usage >&2; exit 64; }
            case "$flag" in
                --tip) tip="$1" ;;
                --scratch) scratch="$1" ;;
                --respawn-root) root="$1" ;;
                --receipt) receipt="$1" ;;
            esac
            shift
            ;;
        *) echo "totos-respawn: unknown option $1" >&2; usage >&2; exit 64 ;;
    esac
done

if [ -n "${CI:-}" ] || [ -n "${GITHUB_ACTIONS:-}" ]; then
    refuse refused "CI is set; tip-exact app jobs stay running and this helper does not cancel them" 78
fi
if [ -n "$soft" ]; then
    refuse soft-digest-void "a caller-supplied soft digest is void and cannot identify the built binary" 2
fi
if [ "$decide" -eq 1 ]; then
    [ -z "$tip$scratch$root$receipt" ] || { echo "totos-respawn: --decide reads the observation on stdin" >&2; exit 64; }
    exec python3 -I "$py" verdict
fi
if [ "$(uname -s)" != Darwin ]; then
    refuse not-executed "new-pid smoke runs on a logged-in Mac; this host did not launch Zeus" 2
fi

command -v python3 >/dev/null || refuse refused "python3 is required" 2
[ -x /usr/sbin/lsof ] || refuse refused "lsof is required; a path-only pid would not prove the new binary" 2
[ -n "${HOME:-}" ] || refuse refused "HOME is required to locate the scratch worktree" 2

export GIT_TERMINAL_PROMPT=0
if ! git -C "$repo" fetch --no-tags origin main; then
    refuse refused "git fetch origin main failed; the previous checkout was not smoked" 2
fi
fetched="$(git -C "$repo" rev-parse origin/main)"
python3 -I -c 'import re,sys; raise SystemExit(0 if re.fullmatch(r"[0-9a-f]{40}", sys.argv[1]) else 1)' "$fetched" \
    || refuse refused "origin/main is not 40 lowercase hex digits" 2
if [ -n "$tip" ] && [ "$tip" != "$fetched" ]; then
    refuse tip-mismatch "--tip is not the fetched origin/main commit" 2 --tip "$tip" --head "$fetched"
fi
tip="$fetched"

if [ -z "$root" ]; then
    root="$HOME/AI-Brain-build"
fi
if [ -z "$scratch" ]; then
    scratch="$root/zeus-totos-respawn/$tip"
fi
mkdir -p "$root"
root="$(cd "$root" && pwd -P)"
case "$scratch" in
    /*) ;;
    *) refuse refused "scratch path is not absolute" 2 --tip "$tip" --head "$tip" ;;
esac
mkdir -p "$(dirname "$scratch")"

if [ ! -e "$scratch" ]; then
    if ! git -C "$repo" worktree add --detach "$scratch" "$tip"; then
        refuse refused "git worktree add failed; the previous checkout was not smoked" 2 --tip "$tip" --head "$tip"
    fi
fi
if [ ! -d "$scratch" ]; then
    refuse refused "scratch worktree was not created" 2 --tip "$tip" --head "$tip"
fi
scratch="$(cd "$scratch" && pwd -P)"
if ! head="$(git -C "$scratch" rev-parse HEAD 2>/dev/null)"; then
    refuse refused "scratch is not a git checkout of the fetched tip" 2 --tip "$tip" --head "$tip"
fi
clean=no
if [ -z "$(git -C "$scratch" status --porcelain)" ]; then
    clean=yes
fi

if [ -z "$receipt" ]; then
    receipt_dir="$root/zeus-totos-respawn/receipts"
    mkdir -p "$receipt_dir"
    chmod 700 "$receipt_dir"
    receipt="$receipt_dir/$(date -u +%Y%m%dT%H%M%SZ)-${tip:0:12}.json"
fi
case "$receipt" in
    /*) ;;
    *) refuse refused "receipt path is not absolute" 2 --tip "$tip" --head "$head" ;;
esac
mkdir -p "$(dirname "$receipt")"
chmod 700 "$(dirname "$receipt")"

binary="$scratch/build/Zeus.app/Contents/MacOS/Zeus"
work="$(mktemp -d "${TMPDIR:-/tmp}/totos-respawn.XXXXXX")"
chmod 700 "$work"
cleanup() { rm -rf "$work"; }
trap cleanup EXIT

snapshot() {
    /usr/sbin/lsof -n -P -F pDin -d txt >"$1" 2>/dev/null || true
}

snapshot "$work/previous.lsof"
set +e
python3 -I "$py" preflight \
    --platform Darwin --tip "$tip" --head "$head" --clean "$clean" \
    --scratch "$scratch" --respawn-root "$root" --binary "$binary" \
    --previous-lsof "$work/previous.lsof" --build-status not-built \
    >"$work/plan.json"
plan_code=$?
set -e
if [ "$plan_code" -eq 0 ]; then
    echo "totos-respawn: preflight returned 0; that is not a new-pid observation" >&2
    exit 2
fi
if [ "$plan_code" -ne 10 ]; then
    cp "$work/plan.json" "$receipt"
    chmod 600 "$receipt"
    echo "totos-respawn: $(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["status"])' "$receipt")" >&2
    echo "receipt: $receipt" >&2
    exit "$plan_code"
fi
action="$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["action"])' "$work/plan.json")"
status="$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["status"])' "$work/plan.json")"
[ "$action" = kill ] && [ "$status" = kill-planned ] || { echo "totos-respawn: preflight did not plan a kill" >&2; exit 2; }

kill_pids="$(python3 -I -c 'import json,sys; print(" ".join(str(pid) for pid in json.load(open(sys.argv[1]))["kill_pids"]))' "$work/plan.json")"
for pid in $kill_pids; do
    case "$pid" in
        ''|*[!0-9]*) echo "totos-respawn: refusing non-numeric pid" >&2; exit 2 ;;
    esac
    if [ "$pid" -lt 2 ]; then
        echo "totos-respawn: refusing pid $pid" >&2
        exit 2
    fi
    kill -TERM "$pid" 2>/dev/null || true
done

wait_dead() {
    local rounds="$1"
    local round pid alive
    for round in $(seq 1 "$rounds"); do
        alive=0
        for pid in $kill_pids; do
            if kill -0 "$pid" 2>/dev/null; then
                alive=1
            fi
        done
        [ "$alive" -eq 0 ] && return 0
        sleep 0.25
    done
    return 1
}
wait_dead 40 || true
if ! wait_dead 1; then
    for pid in $kill_pids; do
        kill -KILL "$pid" 2>/dev/null || true
    done
    wait_dead 12 || true
fi
: >"$work/alive"
for pid in $kill_pids; do
    if kill -0 "$pid" 2>/dev/null; then
        echo "$pid" >>"$work/alive"
    fi
done

if [ -s "$work/alive" ]; then
    set +e
    python3 -I "$py" smoke \
        --platform Darwin --tip "$tip" --head "$head" --clean "$clean" \
        --scratch "$scratch" --respawn-root "$root" --binary "$binary" \
        --previous-lsof "$work/previous.lsof" --alive-file "$work/alive" \
        --build-status not-built --launch-attempted no \
        >"$receipt"
    code=$?
    set -e
    chmod 600 "$receipt"
    echo "totos-respawn: kill-incomplete" >&2
    echo "receipt: $receipt" >&2
    exit "$code"
fi

if ! bash "$scratch/scripts/bundle.sh"; then
    set +e
    python3 -I "$py" smoke \
        --platform Darwin --tip "$tip" --head "$head" --clean "$clean" \
        --scratch "$scratch" --respawn-root "$root" --binary "$binary" \
        --previous-lsof "$work/previous.lsof" --alive-file "$work/alive" \
        --build-status failed --launch-attempted no \
        >"$receipt"
    set -e
    chmod 600 "$receipt"
    echo "totos-respawn: rebuild failed" >&2
    echo "receipt: $receipt" >&2
    exit 2
fi
[ -x "$binary" ] || { echo "totos-respawn: built binary is missing" >&2; exit 2; }
inode="$(/usr/bin/stat -f '%d:%i' "$binary")"
sha="$(/usr/bin/shasum -a 256 "$binary" | awk '{print $1}')"

log="$scratch/build/totos-respawn.log"
python3 -I -c 'import os, sys; os.setsid(); os.execv(sys.argv[1], [sys.argv[1]])' "$binary" >>"$log" 2>&1 &
launch_pid=$!

code=1
for _ in $(seq 1 60); do
    snapshot "$work/candidates.lsof"
    set +e
    python3 -I "$py" smoke \
        --platform Darwin --tip "$tip" --head "$head" --clean "$clean" \
        --scratch "$scratch" --respawn-root "$root" --binary "$binary" \
        --binary-inode "$inode" --binary-sha256 "$sha" \
        --previous-lsof "$work/previous.lsof" --alive-file "$work/alive" \
        --candidates-lsof "$work/candidates.lsof" \
        --build-status built --launch-attempted yes \
        >"$receipt"
    code=$?
    set -e
    status="$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["status"])' "$receipt")"
    case "$status" in
        new-pid-observed|stale-pid|blocked-other-zeus|ambiguous-pid) break ;;
    esac
    if ! kill -0 "$launch_pid" 2>/dev/null; then
        sleep 0.25
        snapshot "$work/candidates.lsof"
        set +e
        python3 -I "$py" smoke \
            --platform Darwin --tip "$tip" --head "$head" --clean "$clean" \
            --scratch "$scratch" --respawn-root "$root" --binary "$binary" \
            --binary-inode "$inode" --binary-sha256 "$sha" \
            --previous-lsof "$work/previous.lsof" --alive-file "$work/alive" \
            --candidates-lsof "$work/candidates.lsof" \
            --build-status built --launch-attempted yes \
            >"$receipt"
        code=$?
        set -e
        break
    fi
    sleep 0.25
done
chmod 600 "$receipt"
status="$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["status"])' "$receipt")"
pid="$(python3 -I -c 'import json,sys; value=json.load(open(sys.argv[1]))["pid"]; print("" if value is None else value)' "$receipt")"
echo "totos-respawn: $status pid=${pid:-none} previous=${kill_pids:-none} tip=$tip"
echo "receipt: $receipt"
echo "product acceptance unpaid; soft digests void"
exit "$code"

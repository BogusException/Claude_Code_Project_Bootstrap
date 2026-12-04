#!/usr/bin/env bash
# build-templates.sh -- build each derived template from templates/claude-code plus overlays/<name>/
#
# Usage:
#   scripts/build-templates.sh           rebuild templates/<name>/ for every overlays/<name>/
#   scripts/build-templates.sh --check   build into a temporary folder; exit 1 when a committed
#                                        template differs from its build
#
# templates/<name>/ is generated: edit templates/claude-code/ or overlays/<name>/, then run this.
# A hook, rule or doc change in claude-code then reaches every derived template.
#
# Overlay rules (paths below overlays/<name>/ mirror templates/<name>/):
#   FILE.append   added to the end of the base FILE (the base file must exist)
#   any other     added, or replaces the base file
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/templates/claude-code"
OVERLAYS="$ROOT/overlays"

die() { printf 'build-templates: %s\n' "$*" >&2; exit 1; }

check=false
case "${1:-}" in
    "") ;;
    --check) check=true ;;
    *) die "unknown argument: $1 (use --check or nothing)" ;;
esac

# build_one OVERLAY_DIR OUT_DIR
build_one() {
    local overlay="$1" out="$2" src rel target
    rm -rf -- "$out"
    cp -a -- "$BASE" "$out"
    while IFS= read -r -d '' src; do
        rel="${src#"$overlay"/}"
        if [[ "$rel" == *.append ]]; then
            target="$out/${rel%.append}"
            [[ -f "$target" ]] || die "${rel}: base file ${rel%.append} does not exist in templates/claude-code"
            cat -- "$src" >> "$target"
        else
            mkdir -p -- "$(dirname -- "$out/$rel")"
            cp -p -- "$src" "$out/$rel"
        fi
    done < <(find "$overlay" -type f -print0 | sort -z)
}

[[ -d "$BASE" ]] || die "base template not found: $BASE"
[[ -d "$OVERLAYS" ]] || exit 0

status=0
tmp=""
if [[ "$check" == true ]]; then
    tmp="$(mktemp -d)"
    trap 'rm -rf -- "$tmp"' EXIT
fi
for overlay in "$OVERLAYS"/*/; do
    overlay="${overlay%/}"
    name="$(basename -- "$overlay")"
    [[ "$name" =~ ^[a-z][a-z0-9-]*$ ]] || die "bad overlay name: $name"
    [[ "$name" != claude-code && "$name" != global ]] || die "overlay name is reserved: $name"
    if [[ "$check" == true ]]; then
        build_one "$overlay" "$tmp/$name"
        if ! diff -r -q -- "$tmp/$name" "$ROOT/templates/$name" >/dev/null 2>&1; then
            printf 'build-templates: templates/%s is out of date. Run scripts/build-templates.sh\n' "$name" >&2
            diff -r -q -- "$tmp/$name" "$ROOT/templates/$name" >&2 || true
            status=1
        fi
    else
        build_one "$overlay" "$ROOT/templates/$name"
        printf 'built templates/%s\n' "$name"
    fi
done
exit "$status"

#!/usr/bin/env bash
# build-templates.sh -- build each derived template from templates/claude-code plus overlays/<name>/
#   and generate every template's project/AGENTS.md from its project/CLAUDE.md
#
# Usage:
#   scripts/build-templates.sh           rebuild templates/<name>/ for every overlays/<name>/
#   scripts/build-templates.sh --check   build into a temporary folder; exit 1 when a committed
#                                        template differs from its build
#
# templates/<name>/ is generated: edit templates/claude-code/ or overlays/<name>/, then run this.
# A hook, rule or doc change in claude-code then reaches every derived template.
#
# project/AGENTS.md is generated in every template, claude-code included. Codex does not get
# CLAUDE.md, so AGENTS.md carries the same directives (see agents_from_claude). Edit CLAUDE.md,
# never AGENTS.md.
#
# Overlay rules (paths below overlays/<name>/ mirror templates/<name>/):
#   .remove       one base path per line (project/run.sh); each is deleted before the overlay is
#                 applied. Blank lines and # comments are skipped. A path that does not exist
#                 stops the build, so a renamed base file cannot slip back into the template.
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

# agents_from_claude CLAUDE_MD OUT_FILE
# AGENTS.md is CLAUDE.md with 3 edits: the title, the opening line, and the Codex section, which
# no longer points at a CLAUDE.md that a Codex project does not have. A missing source text
# stops the build, so a rewrite of CLAUDE.md cannot silently leave a stale AGENTS.md.
agents_from_claude() {
    local content old new
    content="$(cat -- "$1"; printf x)"; content="${content%x}"
    swap() {
        [[ "$content" == *"$1"* ]] || die "$(basename -- "$(dirname -- "$2")")/CLAUDE.md no longer contains the text AGENTS.md is built from: ${1%%$'\n'*}"
        content="${content/"$1"/"$3"}"
    }
    swap "# CLAUDE.md"$'\n' "$2" "# AGENTS.md"$'\n'
    swap "This file is the shared source of project directives for Claude Code and Codex." "$2" \
         "This file holds the project directives for Codex. Claude Code projects keep the same rules in CLAUDE.md."
    swap "AGENTS.md is only an entry point to this file. Keep all behavioral directives"$'\n'"here; do not maintain a separate copy of these rules for Codex." "$2" \
         "This file is the one directive file in a Codex project. Keep all behavioral"$'\n'"directives here."
    swap "Read applicable .claude/rules/*.md and honor each file's path scope. Claude"$'\n'"settings" "$2" "Claude settings"
    printf '%s' "$content" > "$2"
}

# build_one OVERLAY_DIR OUT_DIR
build_one() {
    local overlay="$1" out="$2" src rel target
    rm -rf -- "$out"
    cp -a -- "$BASE" "$out"
    if [[ -f "$overlay/.remove" ]]; then
        while IFS= read -r rel || [[ -n "$rel" ]]; do
            [[ -z "$rel" || "$rel" == \#* ]] && continue
            [[ "$rel" != /* && "$rel" != *..* ]] || die "$(basename -- "$overlay")/.remove: path must be relative, without '..': $rel"
            [[ -e "$out/$rel" ]] || die "$(basename -- "$overlay")/.remove: $rel does not exist in templates/claude-code"
            rm -rf -- "${out:?}/$rel"
        done < "$overlay/.remove"
    fi
    while IFS= read -r -d '' src; do
        rel="${src#"$overlay"/}"
        [[ "$rel" == .remove ]] && continue
        if [[ "$rel" == *.append ]]; then
            target="$out/${rel%.append}"
            [[ -f "$target" ]] || die "${rel}: base file ${rel%.append} does not exist in templates/claude-code"
            cat -- "$src" >> "$target"
        else
            mkdir -p -- "$(dirname -- "$out/$rel")"
            cp -p -- "$src" "$out/$rel"
        fi
    done < <(find "$overlay" -type f -print0 | sort -z)
    agents_from_claude "$out/project/CLAUDE.md" "$out/project/AGENTS.md"
}

[[ -d "$BASE" ]] || die "base template not found: $BASE"
[[ -d "$OVERLAYS" ]] || exit 0

status=0
tmp=""
if [[ "$check" == true ]]; then
    tmp="$(mktemp -d)"
    trap 'rm -rf -- "$tmp"' EXIT
fi
# The base template: only its AGENTS.md is generated.
if [[ "$check" == true ]]; then
    agents_from_claude "$BASE/project/CLAUDE.md" "$tmp/AGENTS.md"
    if ! cmp -s -- "$tmp/AGENTS.md" "$BASE/project/AGENTS.md"; then
        printf 'build-templates: templates/claude-code/project/AGENTS.md is out of date. Run scripts/build-templates.sh\n' >&2
        status=1
    fi
else
    agents_from_claude "$BASE/project/CLAUDE.md" "$BASE/project/AGENTS.md"
    printf 'built templates/claude-code/project/AGENTS.md\n'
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

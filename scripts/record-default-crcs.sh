#!/usr/bin/env bash
# record-default-crcs.sh -- append template-default CRC32s to templates/.default-crcs.json
#
# Usage:
#   scripts/record-default-crcs.sh                 record the working tree under MKPROJ_VERSION
#   scripts/record-default-crcs.sh --tag v3.1.0    record a tagged release (git show TAG:path)
#   scripts/record-default-crcs.sh --all-tags      record every v3.x tag (seed or repair)
#
# Run it (no arguments) as part of every release, after the template files are
# final and MKPROJ_VERSION is bumped. It is idempotent: re-recording a version
# rewrites that version's entry only.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TABLE="${DEFAULT_CRCS_FILE:-$ROOT/templates/.default-crcs.json}"
source "$ROOT/lib/defaults.sh"

die() { printf 'record-default-crcs: %s\n' "$*" >&2; exit 1; }
command -v jq >/dev/null || die "jq is required"

# map_rel TEMPLATE_SUBPATH  (path below templates/<name>/) -> project-relative path
# Mirrors template_to_project_path in lib/registry.sh.
map_rel() {
    local sub="$1" base
    base="$(basename "$sub")"
    if [[ "$base" == ".gitkeep" ]]; then return 0; fi
    case "$sub" in
        project/*)        printf '%s\n' "${sub#project/}" ;;
        claude/hooks/*)   printf '.claude/hooks/%s\n' "$base" ;;
        claude/rules/*)   printf '.claude/rules/%s\n' "$base" ;;
        claude/skills/*)  printf '.claude/skills/%s\n' "$base" ;;
        git-hooks/*)      printf '.githooks/%s\n' "$base" ;;
    esac
}

# merge_entry TEMPLATE VERSION ENTRY_JSON
merge_entry() {
    local tname="$1" version="$2" entry="$3" tmp
    [[ -f "$TABLE" ]] || printf '{"format":1,"templates":{}}\n' > "$TABLE"
    tmp="$(mktemp "$TABLE.XXXXXXXX")"
    jq -S --arg t "$tname" --arg v "$version" --argjson e "$entry" \
        '.templates[$t][$v] = $e' "$TABLE" > "$tmp"
    mv -T -- "$tmp" "$TABLE"
}

# record_tree: working tree
record_tree() {
    local version
    version="$(sed -n 's/^MKPROJ_VERSION="\([^"]*\)".*/\1/p' "$ROOT/bootstrap.sh" | head -n 1)"
    [[ -n "$version" ]] || die "cannot read MKPROJ_VERSION from bootstrap.sh"
    local tdir tname entry f sub rel
    for tdir in "$ROOT"/templates/*/; do
        tname="$(basename "$tdir")"
        if [[ "$tname" == global ]]; then continue; fi
        entry='{}'
        while IFS= read -r -d '' f; do
            sub="${f#"$tdir"}"
            rel="$(map_rel "$sub")"
            if [[ -z "$rel" ]]; then continue; fi
            entry="$(jq --arg p "$rel" --arg c "$(crc32_file "$f")" '.[$p] = $c' <<< "$entry")"
        done < <(find "$tdir" -type f -print0 | sort -z)
        merge_entry "$tname" "$version" "$entry"
        printf 'recorded %s %s (%s files)\n' "$tname" "$version" "$(jq 'length' <<< "$entry")"
    done
}

# record_tag TAG: tagged release
record_tag() {
    local tag="$1" version="${1#v}"
    git -C "$ROOT" rev-parse -q --verify "refs/tags/$tag" >/dev/null || die "no such tag: $tag"
    local paths path tname sub rel cur
    paths="$(git -C "$ROOT" ls-tree -r --name-only "$tag" -- templates)"
    local -A entries=()
    while IFS= read -r path; do
        [[ -n "$path" ]] || continue
        sub="${path#templates/}"
        tname="${sub%%/*}"
        if [[ "$tname" == global || "$sub" != */* ]]; then continue; fi
        rel="$(map_rel "${sub#*/}")"
        if [[ -z "$rel" ]]; then continue; fi
        local crc
        crc="$(git -C "$ROOT" show "$tag:$path" | crc32_stdin)"
        cur="${entries[$tname]:-}"
        if [[ -z "$cur" ]]; then cur='{}'; fi
        entries[$tname]="$(jq --arg p "$rel" --arg c "$crc" '.[$p] = $c' <<< "$cur")"
    done <<< "$paths"
    for tname in "${!entries[@]}"; do
        merge_entry "$tname" "$version" "${entries[$tname]}"
        printf 'recorded %s %s (%s files)\n' "$tname" "$version" "$(jq 'length' <<< "${entries[$tname]}")"
    done
}

if (( $# == 0 )); then
    record_tree
    exit 0
fi
while (( $# )); do
    case "$1" in
        --tag)
            (( $# >= 2 )) || die "--tag needs a value"
            record_tag "$2"; shift 2 ;;
        --all-tags)
            while IFS= read -r t; do
                case "$t" in v3.*) record_tag "$t" ;; esac
            done < <(git -C "$ROOT" tag --list 'v[0-9]*' | sort -V)
            shift ;;
        -h|--help)
            sed -n '2,12p' "${BASH_SOURCE[0]}"; exit 0 ;;
        *) die "unknown argument: $1" ;;
    esac
done

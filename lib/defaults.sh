#!/usr/bin/env bash
# defaults.sh -- historical template-default CRC32 table (TODO-C)
#
# templates/.default-crcs.json maps template -> version -> project-relative
# path -> CRC32 of that file as shipped in that release (unrendered, so the
# {{PROJECT_NAME}} placeholder is still in the text). A file on disk whose CRC
# matches an OLDER default is untouched template output and is safe to
# overwrite with the current default.
#
# Append the current release with scripts/record-default-crcs.sh.

# crc32_stdin -- prints the CRC32 (8 lowercase hex digits, zlib/gzip variant)
# of standard input. The gzip trailer holds CRC32 then size, little-endian.
crc32_stdin() {
    local hex
    hex="$(gzip -c | tail -c 8 | od -An -N4 -v -tx1 | tr -d ' \n')"
    printf '%s%s%s%s\n' "${hex:6:2}" "${hex:4:2}" "${hex:2:2}" "${hex:0:2}"
}

# crc32_file PATH
crc32_file() { crc32_stdin < "$1"; }

# default_crcs_file -- path of the table
default_crcs_file() {
    printf '%s\n' "${DEFAULT_CRCS_FILE:-${TEMPLATES_DIR:-}/.default-crcs.json}"
}

# default_crcs_for REL_PATH
# Lists every recorded CRC (any version) for the path, one per line, unique.
default_crcs_for() {
    local rel="$1" table tname
    table="$(default_crcs_file)"
    if [[ ! -f "$table" ]]; then return 0; fi
    tname="$(basename "${TEMPLATE_DIR:-claude-code}")"
    jq -r --arg t "$tname" --arg p "$rel" \
        '[.templates[$t] // {} | .[] | .[$p]? | select(. != null)] | unique[]' \
        "$table" 2>/dev/null || true
}

# _crc32_unrendered FILE PROJECT_NAME
# CRC32 of FILE with PROJECT_NAME turned back into the {{PROJECT_NAME}}
# placeholder, so a rendered file can be compared with the raw table value.
_crc32_unrendered() {
    local f="$1" name="$2" esc
    esc="$(printf '%s' "$name" | sed 's/[][\.*^$/]/\\&/g')"
    sed "s/$esc/{{PROJECT_NAME}}/g" "$f" | crc32_stdin
}

# _disk_crc_candidates PROJECT_DIR REL
# Prints the raw CRC of the file on disk, then the un-rendered CRC.
_disk_crc_candidates() {
    local project_dir="$1" rel="$2" f name
    f="$project_dir/$rel"
    name="$(basename "$project_dir")"
    crc32_file "$f"
    if [[ -n "$name" ]] && grep -qF -- "$name" "$f" 2>/dev/null; then
        _crc32_unrendered "$f" "$name"
    fi
}

# _current_default_crc REL
# CRC32 of the current template file, unrendered form (same space as the table).
_current_default_crc() {
    local tpl
    tpl="$(project_to_template_path "$1")"
    if [[ -f "$tpl" ]]; then crc32_file "$tpl"; fi
}

# file_matches_old_default PROJECT_DIR REL
# Returns 0 when the file on disk is byte-identical (after un-rendering) to a
# recorded older default and is NOT already the current default.
file_matches_old_default() {
    local project_dir="$1" rel="$2"
    if [[ ! -f "$project_dir/$rel" || -L "$project_dir/$rel" ]]; then return 1; fi
    local known cur c
    known="$(default_crcs_for "$rel")"
    if [[ -z "$known" ]]; then return 1; fi
    cur="$(_current_default_crc "$rel")"
    if [[ -z "$cur" ]]; then return 1; fi
    local -a cands
    mapfile -t cands < <(_disk_crc_candidates "$project_dir" "$rel")
    for c in "${cands[@]}"; do
        if [[ "$c" == "$cur" ]]; then return 1; fi
    done
    for c in "${cands[@]}"; do
        if grep -qxF -- "$c" <<< "$known"; then return 0; fi
    done
    return 1
}

# file_matches_any_default PROJECT_DIR REL
# Returns 0 when the file is the current default or any recorded older one.
file_matches_any_default() {
    local project_dir="$1" rel="$2"
    if [[ ! -f "$project_dir/$rel" ]]; then return 1; fi
    local known cur c
    known="$(default_crcs_for "$rel")"
    cur="$(_current_default_crc "$rel")"
    local -a cands
    mapfile -t cands < <(_disk_crc_candidates "$project_dir" "$rel")
    for c in "${cands[@]}"; do
        if [[ -n "$cur" && "$c" == "$cur" ]]; then return 0; fi
        if [[ -n "$known" ]] && grep -qxF -- "$c" <<< "$known"; then return 0; fi
    done
    return 1
}

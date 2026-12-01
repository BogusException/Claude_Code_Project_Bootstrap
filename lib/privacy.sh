#!/usr/bin/env bash
# Read-only privacy sweep: grep tracked files for the patterns in each
# project's .claude/private-identifiers.txt. Matched text is never printed.

# privacy_scan_project DIR
# Prints one "file:line  [redacted]" row per hit. Returns 0 clean, 2 hits,
# 1 error. Return codes are explicit so callers never trip the ERR trap.
privacy_scan_project() {
    local dir="$1" ident="$1/.claude/private-identifiers.txt"
    local patfile out errf rc=0 hits=0 path rest
    if [[ ! -f "$ident" ]]; then
        printf '  %-30s  skipped (no .claude/private-identifiers.txt)\n' "$(basename "$dir")"
        return 0
    fi
    if ! git -C "$dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        printf '  %-30s  skipped (not a git repository)\n' "$(basename "$dir")"
        return 0
    fi
    patfile="$(mktemp)"; out="$(mktemp)"; errf="$(mktemp)"
    # Strip CR, comments and blank lines, same rules as scan-secrets.sh.
    tr -d '\r' < "$ident" | grep -vE '^[[:space:]]*(#|$)' > "$patfile" || true
    if [[ ! -s "$patfile" ]]; then
        rm -f -- "$patfile" "$out" "$errf"
        printf '  %-30s  skipped (no active patterns)\n' "$(basename "$dir")"
        return 0
    fi
    # The .example file lists commented sample patterns, so it is excluded.
    git -C "$dir" grep -z -n -I -E -f "$patfile" -- . \
        ':(exclude).claude/private-identifiers.txt.example' >"$out" 2>"$errf" || rc=$?
    if (( rc > 1 )); then
        err "Privacy scan failed in $dir (invalid pattern or git error): $(head -n1 "$errf")"
        rm -f -- "$patfile" "$out" "$errf"
        return 1
    fi
    # With -z, git writes path NUL line NUL content NL. The content is dropped.
    while IFS= read -r -d '' path && IFS= read -r -d '' lineno && IFS= read -r rest; do
        printf '  %s:%s  [redacted]\n' "$path" "$lineno"
        hits=$((hits + 1))
    done < "$out"
    rm -f -- "$patfile" "$out" "$errf"
    if (( hits == 0 )); then
        printf '  %-30s  clean\n' "$(basename "$dir")"
        return 0
    fi
    printf '  %-30s  %d hit(s)\n' "$(basename "$dir")" "$hits"
    return 2
}

# run_privacy_scan_mode: sweep every managed project under SCAN_DIR, plus
# SCAN_DIR itself when it is a git repo with its own identifiers file.
# Returns 0 clean, 1 on error, 2 when any hit exists.
run_privacy_scan_mode() {
    local targets=() line d rc worst=0 t seen=false
    while IFS= read -r line; do
        case "$line" in
            managed:*) targets+=("${line#managed:}") ;;
        esac
    done < <(scan_projects "$SCAN_DIR")
    for t in "${targets[@]}"; do
        if [[ "$t" == "$SCAN_DIR" ]]; then seen=true; fi
    done
    if [[ "$seen" == false && -f "$SCAN_DIR/.claude/private-identifiers.txt" ]]; then
        targets+=("$SCAN_DIR")
    fi
    printf '\nPrivacy sweep (%d project(s)):\n' "${#targets[@]}"
    for d in "${targets[@]}"; do
        rc=0
        privacy_scan_project "$d" || rc=$?
        if (( rc == 1 )); then worst=1; fi
        if (( rc == 2 && worst == 0 )); then worst=2; fi
    done
    return "$worst"
}

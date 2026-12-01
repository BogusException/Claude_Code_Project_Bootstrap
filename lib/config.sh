#!/usr/bin/env bash
# Per-user mkproj config: KEY=VALUE lines, parsed without sourcing.
# Defaults equal the values that were hardcoded before the config existed.

declare -gA MKPROJ_CFG_DEFAULTS=(
    [HOOK_TIMEOUT_GUARD]=10
    [HOOK_TIMEOUT_AUTO_TEST]=30
    [HOOK_TIMEOUT_FORMAT]=10
    [HOOK_TIMEOUT_SESSION_START]=10
    [HOOK_TIMEOUT_NOTIFY]=10
    [HOOK_TIMEOUT_SAVE_RESPONSE]=30
    [HOOK_TIMEOUT_AUTO_COMMIT]=30
    [HOOK_TIMEOUT_GLOBAL_SKILL_IMPORT]=15
    [DIAGNOSE_HOOK_TIMEOUT]=5
)
declare -gA MKPROJ_CFG=()
MKPROJ_CFG_LOADED=false

mkproj_config_file() {
    printf '%s\n' "${MKPROJ_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/mkproj/config}"
}

# Parse one file into MKPROJ_CFG. Bad lines are reported on stderr and skipped,
# so a typo can never change behavior silently or abort a bootstrap run.
mkproj_config_load() {
    local key file line value n=0
    MKPROJ_CFG=()
    for key in "${!MKPROJ_CFG_DEFAULTS[@]}"; do MKPROJ_CFG[$key]="${MKPROJ_CFG_DEFAULTS[$key]}"; done
    MKPROJ_CFG_LOADED=true
    file="$(mkproj_config_file)"
    if [[ ! -f "$file" || ! -r "$file" ]]; then return 0; fi
    while IFS= read -r line || [[ -n "$line" ]]; do
        n=$((n + 1))
        line="${line%$'\r'}"
        if [[ "$line" =~ ^[[:space:]]*(#.*)?$ ]]; then continue; fi
        if [[ ! "$line" =~ ^[[:space:]]*([A-Z][A-Z0-9_]*)[[:space:]]*=[[:space:]]*([^[:space:]]*)[[:space:]]*$ ]]; then
            printf 'mkproj config %s:%d: ignored malformed line\n' "$file" "$n" >&2
            continue
        fi
        key="${BASH_REMATCH[1]}"; value="${BASH_REMATCH[2]}"
        if [[ -z "${MKPROJ_CFG_DEFAULTS[$key]+x}" ]]; then
            printf 'mkproj config %s:%d: ignored unknown key %s\n' "$file" "$n" "$key" >&2
            continue
        fi
        if [[ ! "$value" =~ ^[0-9]{1,3}$ ]] || (( 10#$value < 1 || 10#$value > 600 )); then
            printf 'mkproj config %s:%d: %s must be an integer 1-600; using default %s\n' \
                "$file" "$n" "$key" "${MKPROJ_CFG_DEFAULTS[$key]}" >&2
            continue
        fi
        MKPROJ_CFG[$key]=$((10#$value))
    done < "$file"
    return 0
}

cfg_get() {
    if [[ "$MKPROJ_CFG_LOADED" != true ]]; then mkproj_config_load; fi
    if [[ -z "${MKPROJ_CFG_DEFAULTS[$1]+x}" ]]; then
        printf 'mkproj: unknown config key %s\n' "$1" >&2
        return 1
    fi
    printf '%s\n' "${MKPROJ_CFG[$1]}"
}

#!/usr/bin/env bash
# audit.sh -- fleet audit: one walker, per-project gates, a ledger of decisions,
# and report-only checks. Later steps add the fixes (rename, template sync, purpose).
# Direction and safety rules: CLAUDE.md, section "Direction".

# ---- ledger -----------------------------------------------------------------
# Decisions live in .mkproj ("protected", "declined"). A project without .mkproj
# uses one central file keyed by real path, so a decision is never lost.

_au_state_file() {
    printf '%s/ledger.json\n' "${MKPROJ_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/mkproj}"
}

# _au_read DIR JQ_EXPR [JQ_ARGS...]  Runs JQ_EXPR on the project's ledger object.
_au_read() {
    local dir="$1" expr="$2" state key
    shift 2
    if registry_exists "$dir"; then
        jq -r "$@" "$expr" "$(registry_path "$dir")"
        return 0
    fi
    state="$(_au_state_file)"
    key="$(realpath -- "$dir")"
    if [[ -f "$state" ]]; then
        jq -r --arg k "$key" "$@" ".[\$k] // {} | $expr" "$state"
    fi
    return 0
}

# _au_write DIR JQ_FILTER [JQ_ARGS...]  Applies JQ_FILTER to the ledger object, atomically.
_au_write() {
    local dir="$1" filter="$2" file tmp state key
    shift 2
    if registry_exists "$dir"; then
        file="$(registry_path "$dir")"
        tmp="$(mktemp "$dir/.mkproj.XXXXXXXX")"
        if jq "$@" "$filter" "$file" > "$tmp"; then
            mv -T -- "$tmp" "$file"
        else
            rm -f -- "$tmp"; return 1
        fi
        return 0
    fi
    state="$(_au_state_file)"
    key="$(realpath -- "$dir")"
    mkdir -p -- "$(dirname -- "$state")"
    if [[ ! -f "$state" ]]; then printf '{}\n' > "$state"; fi
    tmp="$(mktemp "$(dirname -- "$state")/.ledger.XXXXXXXX")"
    if jq --arg k "$key" "$@" ".[\$k] = ((.[\$k] // {}) | $filter)" "$state" > "$tmp"; then
        mv -T -- "$tmp" "$state"
    else
        rm -f -- "$tmp"; return 1
    fi
}

# ledger_is_protected DIR
ledger_is_protected() { [[ "$(_au_read "$1" '.protected // false')" == true ]]; }

# ledger_set_protected DIR true|false
ledger_set_protected() { _au_write "$1" '.protected = $v' --argjson v "$2"; }

# ledger_declined_date DIR CHECK FINGERPRINT  Prints the date a finding was declined, or nothing.
ledger_declined_date() { _au_read "$1" '.declined[$k] // empty' --arg k "$2:$3"; }

# ledger_decline DIR CHECK FINGERPRINT
ledger_decline() {
    _au_write "$1" '.declined[$k] = $d' --arg k "$2:$3" --arg d "$(date -u +%Y-%m-%d)"
}

# ledger_clear_decline DIR CHECK FINGERPRINT  Used after a fix is applied.
ledger_clear_decline() { _au_write "$1" 'del(.declined[$k])' --arg k "$2:$3"; }

# ---- walker -----------------------------------------------------------------

_au_is_project() {
    [[ -e "$1/.git" || -f "$1/.mkproj" || -f "$1/CLAUDE.md" || -f "$1/AGENTS.md" ]]
}

# audit_projects ROOT  Prints project folders: ROOT itself, or its project subfolders.
audit_projects() {
    local root="$1" d
    if _au_is_project "$root"; then
        printf '%s\n' "$root"
        return 0
    fi
    while IFS= read -r -d '' d; do
        if _au_is_project "$d"; then printf '%s\n' "$d"; fi
    done < <(find "$root" -mindepth 1 -maxdepth 1 -type d ! -name '.*' -print0 2>/dev/null | sort -z || true)
}

# ---- gate -------------------------------------------------------------------

# _au_build_live_index  Lists every claude or codex process once, as "cwd<TAB>pid:program".
# One find call instead of one readlink per process per project: a per-project scan took
# 6 seconds each on 950 processes. An idle terminal shell is not a session.
AUDIT_LIVE_INDEX=()
AUDIT_LIVE_BUILT=false
_au_build_live_index() {
    local piddir target pid arg base
    local -a args
    AUDIT_LIVE_INDEX=()
    while IFS=$'\t' read -r piddir target; do
        pid="${piddir##*/}"
        args=()
        mapfile -d '' -t args 2>/dev/null < "$piddir/cmdline" || true
        for arg in "${args[@]}"; do
            base="${arg##*/}"
            if [[ "$base" == claude || "$base" == codex ]]; then
                AUDIT_LIVE_INDEX+=("$target"$'\t'"$pid:$base")
                break
            fi
        done
    done < <(find /proc -maxdepth 2 -name cwd -printf '%h\t%l\n' 2>/dev/null || true)
    AUDIT_LIVE_BUILT=true
}

# _au_live_sessions DIR  Prints pid:program for each claude or codex process working inside DIR.
_au_live_sessions() {
    local real entry cwd who
    real="$(realpath -- "$1")"
    if [[ "$AUDIT_LIVE_BUILT" != true ]]; then _au_build_live_index; fi
    for entry in "${AUDIT_LIVE_INDEX[@]}"; do
        cwd="${entry%%$'\t'*}"; who="${entry#*$'\t'}"
        if [[ "$cwd" == "$real" || "$cwd" == "$real"/* ]]; then printf '%s\n' "$who"; fi
    done
}

# audit_gate DIR  Prints why the project must not be changed and returns 0. Returns 1 when it may be.
audit_gate() {
    local dir="$1" pids joined="" r
    local -a reasons=()
    if git -C "$dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        if [[ -n "$(git -C "$dir" status --porcelain 2>/dev/null || true)" ]]; then reasons+=("uncommitted changes"); fi
    else
        reasons+=("not a git repository")
    fi
    pids="$(_au_live_sessions "$dir")"
    if [[ -n "$pids" ]]; then reasons+=("live session ${pids//$'\n'/ }"); fi
    if _rn_lock_running "$dir"; then reasons+=("mkproj lock held"); fi
    if (( ${#reasons[@]} == 0 )); then return 1; fi
    for r in "${reasons[@]}"; do joined="${joined:+$joined; }$r"; done
    printf '%s\n' "$joined"
}

# scan_gate DIR  Prints why a scan must leave the project alone and returns 0. Returns 1 when it may write.
# A folder without git is allowed: it has no uncommitted state to mix with.
scan_gate() {
    local dir="$1" reason
    if ledger_is_protected "$dir"; then printf 'protected\n'; return 0; fi
    reason="$(audit_gate "$dir")" || return 1
    reason="${reason#not a git repository}"
    reason="${reason#; }"
    if [[ -z "$reason" ]]; then return 1; fi
    printf '%s\n' "$reason"
}

# ---- checks (report only) ---------------------------------------------------

# _au_excluded NAME  True for names the rename check must leave alone.
_au_excluded() {
    local name="$1" base ex
    base="${name#cc-}"; base="${base#cx-}"
    for ex in "${RENAME_DEFAULT_EXCLUDES[@]}" "${EXCLUDE_NAMES[@]}"; do
        if [[ "$name" == "$ex" || "$base" == "$ex" ]]; then return 0; fi
    done
    return 1
}

# _au_findings DIR  Prints CHECK<TAB>fingerprint<TAB>detail, one line per finding.
_au_findings() {
    local dir="$1" name agent target ver note
    name="$(basename -- "$dir")"
    agent="$(_rn_detect_agent "$dir")"
    case "$agent" in
        ambiguous)
            printf 'AMBIGUOUS\t-\tCLAUDE.md and AGENTS.md both look real\n' ;;
        none)
            if [[ "$name" == cc-* || "$name" == cx-* ]]; then
                printf 'NOAGENT\t%s\tname has a prefix but the project has no CLAUDE.md or AGENTS.md\n' "$name"
            fi ;;
        claude|codex)
            if ! registry_exists "$dir"; then
                printf 'UNMANAGED\t%s\tno .mkproj, adopt it\n' "$agent"
            else
                ver="$(registry_read "$dir" '.mkproj_version // "?"')"
                if [[ "$ver" != "$MKPROJ_VERSION" ]]; then
                    printf 'DRIFT\t%s\tinstalled %s, current %s\n' "$ver" "$ver" "$MKPROJ_VERSION"
                fi
            fi
            target="$(_rn_target_name "$name" "$agent" "$(_rn_template_prefix "$dir")")"
            if [[ "$target" != "$name" ]] && ! _au_excluded "$name"; then
                note=""
                # validate_name allows only a-z, 0-9, _ and -. An older folder with capitals or
                # spaces cannot be renamed by rename-prefix until that rule is decided.
                if ! validate_name "$target" >/dev/null 2>&1; then note=" [not a valid mkproj name, rename by hand]"; fi
                printf 'RENAME\t%s\t%s -> %s%s\n' "$target" "$name" "$target" "$note"
            fi ;;
    esac
}

# ---- run --------------------------------------------------------------------

# _au_emit STATUS NAME DETAIL
_au_emit() {
    if [[ "${AUDIT_PORCELAIN:-false}" == true ]]; then
        printf '%s\t%s\t%s\n' "$1" "$2" "$3"
    else
        printf '%-10s %-30s %s\n' "$1" "$2" "$3"
    fi
}

# audit_run ROOT PORCELAIN QUIET  Returns 0 when clean, 2 when there are findings.
# QUIET prints finding lines only. A clean run prints nothing.
audit_run() {
    local root quiet="$3" d name gate check fp detail declined
    local projects=0 findings=0 blocked=0 protected=0
    # "." or a relative path must report the folder's real name.
    root="$(realpath -- "$1")"
    AUDIT_PORCELAIN="$2"
    _au_build_live_index
    while IFS= read -r d; do
        if [[ -z "$d" ]]; then continue; fi
        projects=$((projects + 1))
        name="$(basename -- "$d")"
        if ledger_is_protected "$d"; then
            protected=$((protected + 1))
            if [[ "$quiet" != true ]]; then _au_emit PROTECTED "$name" "protected, never changed"; fi
            continue
        fi
        while IFS=$'\t' read -r check fp detail; do
            if [[ -z "$check" ]]; then continue; fi
            findings=$((findings + 1))
            declined="$(ledger_declined_date "$d" "$check" "$fp")"
            if [[ -n "$declined" ]]; then detail="$detail (declined $declined, asked again on apply)"; fi
            _au_emit "$check" "$name" "$detail"
        done < <(_au_findings "$d")
        if gate="$(audit_gate "$d")"; then
            blocked=$((blocked + 1))
            if [[ "$quiet" != true ]]; then _au_emit BLOCKED "$name" "$gate"; fi
        fi
    done < <(audit_projects "$root")
    if [[ "$quiet" != true && "$AUDIT_PORCELAIN" != true ]]; then
        printf '\nprojects=%d  findings=%d  blocked=%d  protected=%d\n' "$projects" "$findings" "$blocked" "$protected"
    fi
    if (( findings > 0 )); then return 2; fi
    return 0
}

# audit_protect DIR true|false
audit_protect() {
    local dir value="$2"
    dir="$(realpath -- "$1")"
    if ! _au_is_project "$dir"; then err "Not a project folder: $dir"; return 1; fi
    ledger_set_protected "$dir" "$value"
    if [[ "$value" == true ]]; then log "protected: $dir"; else log "unprotected: $dir"; fi
}

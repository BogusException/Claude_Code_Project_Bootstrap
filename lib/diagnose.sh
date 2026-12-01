#!/usr/bin/env bash
# mkproj diagnose --hooks: execute every hook in a settings.json and report.
# Read-only by design, with one cheap safeguard: commands whose text matches
# MKPROJ_DIAG_MUTATING are skipped, not run. The match is a text heuristic,
# not a sandbox. A hook script that mutates state without these words in its
# command line still runs, so point this at settings you trust.

MKPROJ_DIAG_MUTATING='(^|[[:space:];&|])(rm|mv|cp|dd|mkfs|git[[:space:]]+(commit|push|reset|clean|checkout|add)|sudo|chmod|chown|kill|pkill|curl|wget)([[:space:]]|$)'

diag_default_settings() {
    printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
}

# Minimal harmless payload using fields Claude Code sends to every hook.
diag_payload() {
    jq -cn --arg e "$1" '{hook_event_name:$e, session_id:"mkproj-diagnose", cwd:"/", transcript_path:"/dev/null", tool_name:"Bash", tool_input:{command:"true"}}'
}

# Owner: plugin name from a plugins/ path, else script basename, else first word.
diag_owner() {
    local hook_cmd="$1" word
    if [[ "$hook_cmd" =~ /plugins/(cache/|marketplaces/)?([^/[:space:]]+) ]]; then
        printf 'plugin:%s\n' "${BASH_REMATCH[2]}"; return 0
    fi
    for word in $hook_cmd; do
        if [[ "$word" == */* ]]; then printf 'script:%s\n' "${word##*/}"; return 0; fi
    done
    printf 'cmd:%s\n' "${hook_cmd%% *}"
}

# Exit 0 when every hook passes, 2 when any fails or times out, 1 on usage errors.
diagnose_hooks() {
    local settings timeout_s tool
    if [[ -n "${HOOKS_SETTINGS:-}" ]]; then settings="$HOOKS_SETTINGS"; else settings="$(diag_default_settings)"; fi
    for tool in jq timeout; do
        if ! command -v "$tool" >/dev/null 2>&1; then err "Required command absent: $tool"; return 1; fi
    done
    timeout_s="$(cfg_get DIAGNOSE_HOOK_TIMEOUT)"
    if [[ ! -f "$settings" ]]; then err "Settings file not found: $settings"; return 1; fi
    if ! jq -e . "$settings" >/dev/null 2>&1; then err "Settings file is not valid JSON: $settings"; return 1; fi

    local rows event hook_cmd hook_to limit owner payload start end ms rc status failed=false total=0
    printf 'Settings: %s (default timeout %ss, per-hook timeout from settings when set)\n' "$settings" "$timeout_s"
    printf '%-18s %-9s %6s  %-28s %s\n' EVENT RESULT MS OWNER COMMAND
    # Hooks without a command field (prompt or agent hooks) are not listed.
    rows="$(jq -r '.hooks // {} | to_entries[] | .key as $e | .value[]? | .hooks[]? | select(.command? != null) | [$e, (.timeout // "-"), .command] | @tsv' "$settings")"
    while IFS=$'\t' read -r event hook_to hook_cmd; do
        if [[ -z "$event" ]]; then continue; fi
        total=$((total + 1))
        owner="$(diag_owner "$hook_cmd")"
        if [[ "$hook_cmd" =~ $MKPROJ_DIAG_MUTATING ]]; then
            printf '%-18s %-9s %6s  %-28s %s\n' "$event" SKIPPED - "$owner" "$hook_cmd"
            continue
        fi
        payload="$(diag_payload "$event")"
        # A hook's own timeout from settings.json wins, as in Claude Code. The config value covers hooks without one.
        limit="$timeout_s"
        if [[ "$hook_to" =~ ^[0-9]+$ ]]; then limit="$hook_to"; fi
        start=$(date +%s%N)
        rc=0
        # Here-string, not a pipe: a hook that ignores stdin must not turn into SIGPIPE under pipefail.
        CLAUDE_PROJECT_DIR="$PWD" timeout --kill-after=1 "$limit" bash -c "$hook_cmd" <<< "$payload" >/dev/null 2>&1 || rc=$?
        end=$(date +%s%N)
        ms=$(( (end - start) / 1000000 ))
        if (( rc == 0 )); then
            status=PASS
        elif (( rc == 124 || rc == 137 )); then
            status=TIMEOUT; failed=true
        else
            status="FAIL($rc)"; failed=true
        fi
        printf '%-18s %-9s %6d  %-28s %s\n' "$event" "$status" "$ms" "$owner" "$hook_cmd"
    done <<< "$rows"
    printf '%d hook(s) examined.\n' "$total"
    if [[ "$failed" == true ]]; then return 2; fi
    return 0
}

#!/usr/bin/env bash
# dedupe.sh -- mkproj dedupe-md: remove the vestigial one of CLAUDE.md / AGENTS.md (TODO-B)
#
# A file is "default" when its CRC32 equals the current template or any
# recorded older default (templates/.default-crcs.json). Rules:
#   one default, one customized  -> the default one is removable
#   both default                 -> the stored agent decides; none or unset: undecided
#   both customized              -> keep both
# A stored claude/codex agent that contradicts the survivor blocks the removal.
# Symlinked or hard-linked pairs are never touched. Dry-run unless apply=true.

# _dedupe_log FILE TIMESTAMP KIND ACTION FROM TO REASON
# KIND is ACTION or FAILED. Two lines per entry, then a blank line.
_dedupe_log() {
    printf '[%s] %s: %s %s -> %s\nREASON: %s\n\n' "$2" "$3" "$4" "$5" "$6" "$7" >> "$1"
}

# dedupe_md PROJECT_DIR APPLY
dedupe_md() {
    local dir apply="$2"
    dir="$(realpath -- "$1")"
    local name; name="$(basename "$dir")"
    local c="$dir/CLAUDE.md" a="$dir/AGENTS.md"

    printf 'dedupe-md: %s\n' "$dir"
    if [[ ! -e "$c" || ! -e "$a" ]]; then
        printf '  nothing to do: CLAUDE.md and AGENTS.md are not both present\n'
        return 0
    fi
    if [[ -L "$c" || -L "$a" || "$c" -ef "$a" ]]; then
        printf '  skipped: CLAUDE.md or AGENTS.md is a symlink or hard link, never touched\n'
        return 0
    fi

    local persisted agent
    persisted="$(registry_agent "$dir")"; agent="$persisted"
    case "${LAUNCH_AGENT:-ask}" in
        claude|codex|none) agent="$LAUNCH_AGENT" ;;
    esac
    local c_state=customized a_state=customized
    if file_matches_any_default "$dir" CLAUDE.md; then c_state=default; fi
    if file_matches_any_default "$dir" AGENTS.md; then a_state=default; fi
    printf '  agent:     %s\n  CLAUDE.md: %s\n  AGENTS.md: %s\n' "${agent:-unset}" "$c_state" "$a_state"

    local victim="" survivor_agent="" reason=""
    if [[ "$c_state" == customized && "$a_state" == customized ]]; then
        printf '  result: keep both (both differ from the template default; review by hand)\n'
        return 0
    elif [[ "$c_state" == default && "$a_state" == customized ]]; then
        victim=CLAUDE.md; survivor_agent=codex
        reason="CLAUDE.md equals a template default and AGENTS.md is customized"
    elif [[ "$c_state" == customized && "$a_state" == default ]]; then
        victim=AGENTS.md; survivor_agent=claude
        reason="AGENTS.md equals a template default and CLAUDE.md is customized"
    else
        case "$agent" in
            claude) victim=AGENTS.md; survivor_agent=claude
                    reason="both files are template defaults; stored agent is claude" ;;
            codex)  victim=CLAUDE.md; survivor_agent=codex
                    reason="both files are template defaults; stored agent is codex" ;;
            *)
                printf '  result: undecided (both are template defaults and no claude or codex agent is stored; run update with --agent=claude|codex first)\n'
                return 0 ;;
        esac
    fi
    if [[ "$agent" == claude || "$agent" == codex ]] && [[ "$agent" != "$survivor_agent" ]]; then
        printf '  result: conflict, keep both (stored agent is %s but only the %s file is customized)\n' \
            "$agent" "$survivor_agent"
        return 0
    fi

    printf '  result: REMOVABLE %s (%s)\n' "$victim" "$reason"
    if [[ "$apply" != true ]]; then
        log "  dry-run: pass --apply to delete $victim (backup and log are written first)"
        return 0
    fi

    # --apply: log, back up (verified), then act. Never delete without both.
    local log_dir="${MKPROJ_MIGRATION_LOG_DIR:-$BOOTSTRAP_DIR/responses/internal}"
    local log_file="$log_dir/migration-changelog-${name}.txt"
    local ts; ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    mkdir -p -- "$log_dir"
    local persist=false
    if registry_exists "$dir" && [[ "$persisted" != "$survivor_agent" ]]; then persist=true; fi
    _dedupe_log "$log_file" "$ts" ACTION DELETED "$dir/$victim" - "$reason"
    if [[ "$persist" == true ]]; then
        _dedupe_log "$log_file" "$ts" ACTION MODIFIED "$dir/.mkproj" - \
            "agent set to $survivor_agent so update does not reinstall $victim"
    fi

    local backup="$dir/backups/$victim.$(date -u +%Y%m%d-%H%M%S).dedupe-md.bak"
    if ! mkdir -p -- "$dir/backups" || ! cp -p -- "$dir/$victim" "$backup" ||
       ! cmp -s -- "$dir/$victim" "$backup"; then
        _dedupe_log "$log_file" "$ts" FAILED DELETED "$dir/$victim" - "backup copy failed verification: $backup"
        err "Backup failed, nothing deleted: $victim"
        return 1
    fi
    if [[ "$persist" == true ]]; then registry_set_agent "$dir" "$survivor_agent"; fi
    if ! rm -- "$dir/$victim"; then
        _dedupe_log "$log_file" "$ts" FAILED DELETED "$dir/$victim" - "rm failed"
        err "Delete failed: $victim"
        return 1
    fi
    if registry_exists "$dir"; then registry_remove_file "$dir" "$victim"; fi
    log "  deleted $victim (backup: $backup)"
    log "  log: $log_file"
    log "  git: the deletion is not committed; review with git status"
}

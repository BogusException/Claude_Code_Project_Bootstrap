#!/usr/bin/env bash
# reap.sh -- offer removal of unused, unmodified optional template files

# changelog_write PROJECT_NAME ACTION_LINE REASON [EXTRA_LINE]
# Appends one audit entry. Callers write it BEFORE they act and abort when it
# fails. Same format as the migrate audit log.
changelog_write() {
    local name="$1" action="$2" reason="$3" extra="${4:-}"
    local log_dir="${MKPROJ_CHANGELOG_DIR:-$BOOTSTRAP_DIR/responses/internal}"
    local log_file="$log_dir/migration-changelog-${name}.txt"
    local now; now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    mkdir -p -- "$log_dir" || return 1
    if [[ -n "$extra" ]]; then
        printf '[%s] ACTION: %s\nREASON: %s\n%s\n\n' "$now" "$action" "$reason" "$extra" >> "$log_file" || return 1
    else
        printf '[%s] ACTION: %s\nREASON: %s\n\n' "$now" "$action" "$reason" >> "$log_file" || return 1
    fi
}

# _reap_is_referenced PROJECT_DIR REL_PATH
# Succeeds when a tracked file other than REL_PATH mentions the file name.
# The base name is used on purpose: it also catches relative references.
_reap_is_referenced() {
    local project_dir="$1" rel="$2" base hits
    base="$(basename -- "$rel")"
    hits="$(git -C "$project_dir" grep -lIF -e "$base" -- . ":(exclude,literal)$rel" 2>/dev/null || true)"
    if [[ -n "$hits" ]]; then
        return 0
    fi
    return 1
}

# reap_project PROJECT_DIR APPLY(true|false) MIN_AGE_DAYS
# Dry-run unless APPLY is true. Returns 0 when nothing failed.
reap_project() {
    local project_dir="$1" apply="$2" min_age="$3"
    local registry; registry="$(registry_path "$project_dir")"
    local proj_name; proj_name="$(basename -- "$project_dir")"

    if ! git -C "$project_dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        err "Not a git repository, cannot check references: $project_dir"; return 1
    fi

    local installed_at inst_epoch now_epoch age_days
    installed_at="$(jq -r '.installed_at // empty' "$registry")"
    if [[ -z "$installed_at" ]] || ! inst_epoch="$(date -u -d "$installed_at" +%s 2>/dev/null)"; then
        err "Missing or unreadable installed_at in $registry"; return 1
    fi
    now_epoch="$(date -u +%s)"
    age_days=$(( (now_epoch - inst_epoch) / 86400 ))
    if (( age_days < min_age )); then
        log "  too young: installed $age_days days ago, minimum is $min_age: $project_dir"
        return 0
    fi

    local rel tier st disk_hash tpl_hash inst_hash hashes
    local candidates=() kept=0
    printf '\n%-55s  %s\n' "file" "decision"
    printf '%s\n' "----------------------------------------------------------------------"
    while IFS= read -r rel; do
        tier="$(registry_file_tier "$project_dir" "$rel")"
        [[ "$tier" == "optional" ]] || continue
        st="$(registry_file_status "$project_dir" "$rel")"
        if [[ ! -f "$project_dir/$rel" || -L "$project_dir/$rel" ]]; then
            continue
        fi
        hashes="$(registry_file_hashes "$project_dir" "$rel")"
        tpl_hash="${hashes%% *}"; inst_hash="${hashes##* }"
        disk_hash="$(sha256sum -- "$project_dir/$rel" | cut -d' ' -f1)"
        if [[ "$st" != "installed" ]]; then
            printf '%-55s  keep (status %s)\n' "$rel" "$st"; kept=$((kept + 1)); continue
        fi
        if [[ -z "$tpl_hash" || "$disk_hash" != "$tpl_hash" || "$disk_hash" != "$inst_hash" ]]; then
            printf '%-55s  keep (edited since install)\n' "$rel"; kept=$((kept + 1)); continue
        fi
        if _reap_is_referenced "$project_dir" "$rel"; then
            printf '%-55s  keep (referenced)\n' "$rel"; kept=$((kept + 1)); continue
        fi
        printf '%-55s  REAP\n' "$rel"
        candidates+=("$rel")
    done < <(registry_all_files "$project_dir" | sort)

    printf '\nreap=%d  keep=%d  age_days=%d\n' "${#candidates[@]}" "$kept" "$age_days"
    if (( ${#candidates[@]} == 0 )); then return 0; fi
    if [[ "$apply" != true ]]; then
        log "  dry-run: pass --apply to remove the REAP files (backup first)"
        return 0
    fi

    local backup_root; backup_root="$project_dir/backups/reap-$(date -u +%Y%m%d-%H%M%S)"
    local failed=0 backup
    for rel in "${candidates[@]}"; do
        backup="$backup_root/$rel"
        mkdir -p -- "$(dirname -- "$backup")" || { err "Cannot create backup dir for $rel"; failed=1; continue; }
        if ! cp --preserve=all -- "$project_dir/$rel" "$backup" || ! cmp -s -- "$project_dir/$rel" "$backup"; then
            err "Backup verify failed, file kept: $rel"; failed=1; continue
        fi
        if ! changelog_write "$proj_name" "DELETED $project_dir/$rel -> -" \
            "mkproj reap --apply: unmodified optional template file, no tracked file references it, project age ${age_days}d >= ${min_age}d, backup $backup"; then
            err "Cannot write changelog, file kept: $rel"; failed=1; continue
        fi
        rm -f -- "$project_dir/$rel"
        log "  removed: $rel (backup: $backup)"
    done
    if (( failed )); then return 1; fi
    return 0
}

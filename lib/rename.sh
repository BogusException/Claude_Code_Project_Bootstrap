#!/usr/bin/env bash
# rename.sh -- propose cc-/cx- folder prefixes and fix paths tied to the old name

readonly RENAME_DEFAULT_EXCLUDES=(auto-brain arkitekton)

# _rn_detect_agent DIR
# Echoes claude, codex, none or ambiguous. Uses the agent field of .mkproj when
# it holds a known value, else CLAUDE.md versus AGENTS.md (gotcha G-005).
_rn_detect_agent() {
    local dir="$1" stored=""
    if [[ -f "$dir/.mkproj" ]]; then
        stored="$(jq -r '.agent // empty' "$dir/.mkproj" 2>/dev/null || true)"
    fi
    case "$stored" in
        claude|codex) printf '%s\n' "$stored"; return 0 ;;
        none|other)   printf 'none\n'; return 0 ;;
    esac
    local has_c=false has_a=false
    if [[ -f "$dir/CLAUDE.md" ]]; then has_c=true; fi
    if [[ -f "$dir/AGENTS.md" ]]; then has_a=true; fi
    if [[ "$has_c" == true && "$has_a" == false ]]; then printf 'claude\n'; return 0; fi
    if [[ "$has_c" == false && "$has_a" == true ]]; then printf 'codex\n'; return 0; fi
    if [[ "$has_c" == false ]]; then printf 'none\n'; return 0; fi
    # Both files exist: the one that differs from the template default is real.
    local tpl="$TEMPLATES_DIR/claude-code/project" c_def=false a_def=false
    if [[ -f "$tpl/CLAUDE.md" && "$(sha256sum < "$dir/CLAUDE.md")" == "$(sha256sum < "$tpl/CLAUDE.md")" ]]; then c_def=true; fi
    if [[ -f "$tpl/AGENTS.md" && "$(sha256sum < "$dir/AGENTS.md")" == "$(sha256sum < "$tpl/AGENTS.md")" ]]; then a_def=true; fi
    if [[ "$c_def" == true && "$a_def" == false ]]; then printf 'codex\n'; return 0; fi
    if [[ "$c_def" == false && "$a_def" == true ]]; then printf 'claude\n'; return 0; fi
    printf 'ambiguous\n'
}

# template_prefix TEMPLATE  Prints the folder prefix in templates/TEMPLATE/.prefix (ps-), or nothing.
template_prefix() {
    local t="$1" p
    [[ "$t" =~ ^[a-z][a-z0-9-]*$ && -f "$TEMPLATES_DIR/$t/.prefix" ]] || return 0
    p="$(tr -d '[:space:]' < "$TEMPLATES_DIR/$t/.prefix")"
    [[ "$p" =~ ^[a-z][a-z0-9]*-$ ]] && printf '%s\n' "$p"
    return 0
}

# template_for_name NAME  Prints the template whose prefix starts NAME, or nothing.
template_for_name() {
    local name="$1" d t p
    for d in "$TEMPLATES_DIR"/*/; do
        t="$(basename -- "$d")"
        p="$(template_prefix "$t")"
        if [[ -n "$p" && "$name" == "$p"?* ]]; then printf '%s\n' "$t"; return 0; fi
    done
    return 0
}

# _rn_template_prefix DIR  The folder prefix DIR/.mkproj asks for, or nothing.
# "name_prefix" (for example cc-) wins: a project can keep the prefix of its role (a Claude workspace
# that writes PowerShell stays cc-) while it uses the powershell template. Else the prefix of the
# recorded template (ps-).
_rn_template_prefix() {
    local t="" p=""
    if [[ -f "$1/.mkproj" ]]; then
        p="$(jq -r '.name_prefix // empty' "$1/.mkproj" 2>/dev/null || true)"
        if [[ "$p" =~ ^[a-z][a-z0-9]*-$ ]]; then printf '%s\n' "$p"; return 0; fi
        t="$(jq -r '.template_name // empty' "$1/.mkproj" 2>/dev/null || true)"
    fi
    if [[ -n "$t" ]]; then template_prefix "$t"; fi
    return 0
}

# _rn_target_name NAME AGENT [TEMPLATE_PREFIX]
# A template prefix (ps-) wins over the agent prefix (cc-, cx-). Without a recorded
# template, a folder that already has a template prefix keeps its name.
_rn_target_name() {
    local name="$1" agent="$2" prefix="${3:-}" base="$1"
    case "$name" in
        cc-*) base="${name#cc-}" ;;
        cx-*) base="${name#cx-}" ;;
    esac
    if [[ -n "$prefix" ]]; then
        printf '%s%s\n' "$prefix" "${base#"$prefix"}"
        return 0
    fi
    if [[ -n "$(template_for_name "$name")" ]]; then
        printf '%s\n' "$name"
        return 0
    fi
    case "$agent" in
        claude) printf 'cc-%s\n' "$base" ;;
        codex)  printf 'cx-%s\n' "$base" ;;
        *)      printf '%s\n' "$name" ;;
    esac
}

# _rn_re_escape / _rn_repl_escape TEXT
_rn_re_escape()   { printf '%s' "$1" | sed -e 's/[][\.*^$+?(){}|#/]/\\&/g'; }
_rn_repl_escape() { printf '%s' "$1" | sed -e 's/[\\&#]/\\&/g'; }

# _rn_file_has_path FILE OLD_ABS_PATH
# True for text files that hold OLD as a whole path (not as a prefix of a longer name).
_rn_file_has_path() {
    local f="$1" re hit
    if [[ -L "$f" || ! -f "$f" ]]; then return 1; fi
    if ! grep -Iq . -- "$f" 2>/dev/null; then return 1; fi
    re="$(_rn_re_escape "$2")"
    hit="$(sed -nE "s#${re}([^A-Za-z0-9._-]|\$)#&#p" -- "$f" 2>/dev/null || true)"
    [[ -n "$hit" ]]
}

# _rn_edit_file FILE OLD NEW
_rn_edit_file() {
    local f="$1" re rp
    re="$(_rn_re_escape "$2")"; rp="$(_rn_repl_escape "$3")"
    sed -E -i -e "s#${re}([^A-Za-z0-9._-]|\$)#${rp}\\1#g" -- "$f"
}

# _rn_edit_targets DIR OLD_ABS_PATH
# Prints project-relative paths of files that hold the old path.
_rn_edit_targets() {
    local dir="$1" old="$2" f rel
    if [[ -d "$dir/.venv" && ! -L "$dir/.venv" ]]; then
        if _rn_file_has_path "$dir/.venv/pyvenv.cfg" "$old"; then printf '.venv/pyvenv.cfg\n'; fi
        if [[ -d "$dir/.venv/bin" ]]; then
            while IFS= read -r -d '' f; do
                if _rn_file_has_path "$f" "$old"; then printf '%s\n' "${f#"$dir/"}"; fi
            done < <(find "$dir/.venv/bin" -maxdepth 1 -type f -print0 2>/dev/null || true)
        fi
    fi
    for rel in .claude/settings.json .claude/settings.local.json; do
        if _rn_file_has_path "$dir/$rel" "$old"; then printf '%s\n' "$rel"; fi
    done
}

# _rn_lock_files PATH...  Prints the lock file path used by main() for each path.
_rn_lock_files() {
    local p key
    for p in "$@"; do
        key="$(printf '%s' "$p" | sha256sum | cut -d' ' -f1)"
        printf '%s\n' "/tmp/mkproj-locks-$UID/$key"
    done
}

# _rn_lock_running PATH...  True when another process holds a lock on any path.
_rn_lock_running() {
    local lf fd
    while IFS= read -r lf; do
        if [[ ! -e "$lf" ]]; then continue; fi
        if exec {fd}<"$lf" 2>/dev/null; then
            if ! flock -n "$fd"; then
                exec {fd}<&-
                return 0
            fi
            exec {fd}<&-
        fi
    done < <(_rn_lock_files "$@" | sort -u)
    return 1
}

# _rn_remote_urls DIR  Prints origin URL and push URL values, one per line.
_rn_remote_urls() {
    git -C "$1" config --get-all remote.origin.url 2>/dev/null || true
    git -C "$1" config --get-all remote.origin.pushurl 2>/dev/null || true
}

# rename_prefix_scan ROOT APPLY(true|false)
rename_prefix_scan() {
    local root apply="$2"
    root="$(realpath -- "$1")"
    local logical_root; logical_root="$(cd -- "$1" && pwd)"
    local repos_dir; repos_dir="$(realpath -m -- "${MKPROJ_REPOSITORIES_DIR:-$HOME/Repositories}")"

    local -a excludes=("${RENAME_DEFAULT_EXCLUDES[@]}")
    if (( ${#EXCLUDE_NAMES[@]} )); then excludes+=("${EXCLUDE_NAMES[@]}"); fi

    local -a dirs=()
    mapfile -d '' -t dirs < <(find "$root" -mindepth 1 -maxdepth 1 -type d ! -name '.*' -print0 2>/dev/null | sort -z || true)

    local failures=0 planned=0 renamed=0 d name agent new base ex
    for d in "${dirs[@]}"; do
        name="$(basename -- "$d")"
        if [[ ! -e "$d/.git" && ! -f "$d/.mkproj" ]]; then continue; fi

        base="${name#cc-}"; base="${base#cx-}"
        local skip=false
        for ex in "${excludes[@]}"; do
            if [[ "$name" == "$ex" || "$base" == "$ex" ]]; then skip=true; fi
        done
        if [[ "$skip" == true ]]; then
            printf 'EXCLUDED  %s\n' "$name"; continue
        fi

        agent="$(_rn_detect_agent "$d")"
        if [[ "$agent" == ambiguous ]]; then
            printf 'SKIP      %-30s  agent undecidable (both directive files look alike)\n' "$name"; continue
        fi
        new="$(_rn_target_name "$name" "$agent" "$(_rn_template_prefix "$d")")"
        if [[ "$new" == "$name" ]]; then
            printf 'OK        %-30s  agent=%s\n' "$name" "$agent"; continue
        fi

        planned=$((planned + 1))
        local old_path="$root/$name" new_path="$root/$new"
        printf '\nRENAME    %s -> %s   (agent=%s)\n' "$name" "$new" "$agent"

        # Collect blockers.
        local -a blockers=()
        if ! validate_name "$new" >/dev/null 2>&1; then blockers+=("new name is not a valid project name"); fi
        if [[ -e "$new_path" || -L "$new_path" ]]; then blockers+=("target folder exists"); fi
        if ! git -C "$d" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
            blockers+=("not a git repository, cannot prove the tree is clean")
        elif [[ -n "$(git -C "$d" status --porcelain 2>/dev/null || true)" ]]; then
            blockers+=("git tree is dirty")
        fi
        if _rn_lock_running "$old_path" "$logical_root/$name"; then blockers+=("a mkproj lock is held for this project"); fi

        # Remote and bare repo.
        local old_bare="$repos_dir/$name.git" new_bare="$repos_dir/$new.git" url
        local bare_move=false
        while IFS= read -r url; do
            [[ -n "$url" ]] || continue
            if [[ "$url" == /* && "$(realpath -m -- "$url")" == "$old_bare" ]]; then bare_move=true; fi
        done < <(_rn_remote_urls "$d")
        if [[ "$bare_move" == true ]]; then
            if [[ ! -d "$old_bare" ]]; then
                printf '          origin points to %s but it does not exist: remote left unchanged\n' "$old_bare"
                bare_move=false
            elif [[ -e "$new_bare" || -L "$new_bare" ]]; then
                blockers+=("bare repo target exists: $new_bare")
            else
                printf '          bare repo: %s -> %s, origin URL updated\n' "$old_bare" "$new_bare"
            fi
        fi

        local -a targets=()
        mapfile -t targets < <(_rn_edit_targets "$d" "$old_path")
        local t
        for t in "${targets[@]}"; do printf '          edit path in: %s\n' "$t"; done
        local reg_hits=0
        if registry_exists "$d"; then
            reg_hits="$(jq --arg o "$old_path" '[.. | strings | select(. == $o or startswith($o + "/"))] | length' "$d/.mkproj")"
            if (( reg_hits > 0 )); then printf '          edit %d path value(s) in: .mkproj\n' "$reg_hits"; fi
        fi
        if [[ -d "$d/.venv" && -L "$d/.venv" ]]; then printf '          .venv is a symlink: not edited\n'; fi

        if (( ${#blockers[@]} )); then
            local b
            for b in "${blockers[@]}"; do printf '          BLOCKED: %s\n' "$b"; done
            continue
        fi
        if [[ "$apply" != true ]]; then continue; fi

        # Apply: per-rename confirmation. A closed stdin counts as no.
        local ans="n"
        read_choice ans "  Rename $name -> $new? [y/N]: " n yYnN || ans="n"
        if [[ "$ans" != y ]]; then printf '          declined\n'; continue; fi

        if _rename_apply_one "$root" "$name" "$new" "$d" "$bare_move" "$old_bare" "$new_bare" "$reg_hits" "${targets[@]}"; then
            renamed=$((renamed + 1))
        else
            failures=$((failures + 1))
        fi
    done

    printf '\nplanned=%d  renamed=%d  failed=%d\n' "$planned" "$renamed" "$failures"
    if [[ "$apply" != true && "$planned" -gt 0 ]]; then
        log "  dry-run: pass --apply to confirm each rename"
    fi
    if (( failures )); then return 1; fi
    return 0
}

# _rename_apply_one ROOT OLD NEW OLD_DIR BARE_MOVE OLD_BARE NEW_BARE REG_HITS [TARGET_REL...]
_rename_apply_one() {
    local root="$1" name="$2" new="$3" old_dir="$4" bare_move="$5" old_bare="$6" new_bare="$7" reg_hits="$8"
    shift 8
    local -a targets=("$@")
    local new_dir="$root/$new" lock_fd="" ts
    ts="$(date -u +%Y%m%d-%H%M%S)"

    # Hold the project lock for the whole rename so nothing starts mid-way.
    local lock_dir="/tmp/mkproj-locks-$UID" key
    if [[ -L "$lock_dir" ]]; then err "Refusing symlinked lock directory."; return 1; fi
    (umask 077; mkdir -p -- "$lock_dir")
    key="$(printf '%s' "$old_dir" | sha256sum | cut -d' ' -f1)"
    exec {lock_fd}>"$lock_dir/$key"
    if ! flock -n "$lock_fd"; then
        err "Lock is held for $name, rename skipped."; exec {lock_fd}>&-; return 1
    fi

    # Re-check cleanliness now that the lock is ours.
    if [[ -n "$(git -C "$old_dir" status --porcelain 2>/dev/null || true)" ]]; then
        err "Git tree became dirty: $name"; exec {lock_fd}>&-; return 1
    fi

    # Verified backups of every file that will change. They move with the folder.
    local backup_root="$old_dir/backups/rename-$ts" rel gitcfg
    local -a to_backup=("${targets[@]}")
    if [[ -f "$old_dir/.mkproj" ]]; then to_backup+=(".mkproj"); fi
    for rel in "${to_backup[@]}"; do
        mkdir -p -- "$(dirname -- "$backup_root/$rel")"
        if ! cp --preserve=all -- "$old_dir/$rel" "$backup_root/$rel" || ! cmp -s -- "$old_dir/$rel" "$backup_root/$rel"; then
            err "Backup verify failed: $rel; nothing changed."; exec {lock_fd}>&-; return 1
        fi
    done
    if [[ "$bare_move" == true ]]; then
        gitcfg="$(git -C "$old_dir" rev-parse --absolute-git-dir)/config"
        mkdir -p -- "$backup_root"
        if ! cp --preserve=all -- "$gitcfg" "$backup_root/git-config" || ! cmp -s -- "$gitcfg" "$backup_root/git-config"; then
            err "Backup verify failed: git config; nothing changed."; exec {lock_fd}>&-; return 1
        fi
    fi

    # Log first, act second.
    local reason="mkproj rename-prefix --apply: agent prefix for folder name"
    if ! changelog_write "$name" "RENAMED $old_dir -> $new_dir" "$reason, backups in $new_dir/backups/rename-$ts"; then
        err "Cannot write changelog; nothing changed."; exec {lock_fd}>&-; return 1
    fi
    if [[ "$bare_move" == true ]]; then
        if ! changelog_write "$name" "RENAMED $old_bare -> $new_bare" "$reason, bare repo follows the project folder"; then
            err "Cannot write changelog; nothing changed."; exec {lock_fd}>&-; return 1
        fi
    fi
    local touched="${targets[*]:-}"
    if (( reg_hits > 0 )); then touched="$touched .mkproj"; fi
    if (( ${#targets[@]} > 0 || reg_hits > 0 )); then
        if ! changelog_write "$name" "MODIFIED $new_dir (old path rewritten)" "$reason" "FILES:$touched"; then
            err "Cannot write changelog; nothing changed."; exec {lock_fd}>&-; return 1
        fi
    fi

    local status=0
    mv -T -- "$old_dir" "$new_dir" || { err "mv failed: $old_dir"; exec {lock_fd}>&-; return 1; }
    log "  renamed: $name -> $new"

    if [[ "$bare_move" == true ]]; then
        if mv -T -- "$old_bare" "$new_bare"; then
            local -a urls=()
            mapfile -t urls < <(git -C "$new_dir" config --get-all remote.origin.url 2>/dev/null || true)
            if (( ${#urls[@]} )) && [[ "$(realpath -m -- "${urls[0]}")" == "$old_bare" ]]; then
                git -C "$new_dir" config remote.origin.url "$new_bare" || status=1
            fi
            mapfile -t urls < <(git -C "$new_dir" config --get-all remote.origin.pushurl 2>/dev/null || true)
            if (( ${#urls[@]} )) && [[ "${urls[0]}" == /* && "$(realpath -m -- "${urls[0]}")" == "$old_bare" ]]; then
                git -C "$new_dir" config remote.origin.pushurl "$new_bare" || status=1
            fi
            log "  bare repo: $old_bare -> $new_bare"
        else
            err "Bare repo move failed: $old_bare (origin still points to it)"; status=1
        fi
    fi

    for rel in "${targets[@]}"; do
        if _rn_edit_file "$new_dir/$rel" "$root/$name" "$new_dir"; then
            log "  path fixed: $rel"
        else
            err "Path edit failed: $rel (backup: $new_dir/backups/rename-$ts/$rel)"; status=1
        fi
    done

    if (( reg_hits > 0 )); then
        local reg="$new_dir/.mkproj" tmp
        tmp="$(mktemp "$new_dir/.mkproj.XXXXXXXX")"
        if jq --arg o "$root/$name" --arg n "$new_dir" \
            'walk(if type == "string" and (. == $o or startswith($o + "/")) then $n + .[($o | length):] else . end)' \
            "$reg" > "$tmp"; then
            mv -T -- "$tmp" "$reg"
            log "  path fixed: .mkproj"
        else
            rm -f -- "$tmp"; err "Registry edit failed (backup: $new_dir/backups/rename-$ts/.mkproj)"; status=1
        fi
    fi

    # settings.json is hash-tracked: keep the registry from reading the fix as a user edit.
    for rel in .claude/settings.json; do
        if [[ " ${targets[*]:-} " == *" $rel "* ]] && registry_exists "$new_dir"; then
            local tmp2
            tmp2="$(mktemp "$new_dir/.mkproj.XXXXXXXX")"
            if jq --arg p "$rel" --arg h "$(sha256sum "$new_dir/$rel" | cut -d' ' -f1)" \
                'if .files[$p] then .files[$p].installed_hash = $h else . end' "$new_dir/.mkproj" > "$tmp2"; then
                mv -T -- "$tmp2" "$new_dir/.mkproj"
            else
                rm -f -- "$tmp2"; status=1
            fi
        fi
    done

    exec {lock_fd}>&-
    return "$status"
}

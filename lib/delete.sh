#!/usr/bin/env bash
# delete.sh -- mkproj delete NAME|DIR: remove a project made by mkproj and its traces outside the folder.
#
# Removes: the project folder, the bare repo in ~/Repositories (origin, or NAME.git), the Claude Code
# session history for the folder, the folder's entry in ~/.claude.json, and tmux or screen sessions
# named after the project. It never touches GitHub or any other remote, ~/.bashrc, or global hooks.
#
# Safety: the folder must carry a .mkproj marker, must not be protected, must have no live claude or
# codex process, and the shell must not be inside it. The person types the project name to confirm.
# Without a terminal the confirmation is --confirm=NAME. Without either, the plan prints and nothing changes.

# _dl_encode PATH -- Claude Code's folder name for a path: every non-alphanumeric character becomes "-".
_dl_encode() { printf '%s\n' "${1//[^a-zA-Z0-9]/-}"; }

# _dl_candidate ARG -- the folder a name or path points at: ARG itself, ./ARG, or ~/Projects/ARG.
_dl_candidate() {
    local arg="$1"
    if [[ "$arg" == */* || -d "$arg" ]]; then printf '%s\n' "$arg"
    elif [[ -d "$PWD/$arg" ]]; then printf '%s\n' "$PWD/$arg"
    elif [[ -d "$HOME/Projects/$arg" ]]; then printf '%s\n' "$HOME/Projects/$arg"
    else err "No project folder named $arg here or in ~/Projects."; return 1; fi
}

# _dl_resolve ARG -- prints the absolute project folder for a name or a path, or returns 1.
_dl_resolve() {
    local cand
    cand="$(_dl_candidate "$1")" || return 1
    [[ ! -L "$cand" ]] || { err "Refusing a symlink: $cand"; return 1; }
    [[ -d "$cand" ]] || { err "Not a directory: $cand"; return 1; }
    realpath -- "$cand"
}

# _dl_sessions NAME -- prints "tmux:SESSION" or "screen:ID.NAME" for each session named NAME or NAME-N.
_dl_sessions() {
    local name="$1" s
    if command -v tmux >/dev/null 2>&1; then
        while IFS= read -r s; do
            if [[ "$s" == "$name" || "$s" =~ ^${name}-[0-9]+$ ]]; then printf 'tmux:%s\n' "$s"; fi
        done < <(tmux list-sessions -F '#S' 2>/dev/null || true)
    fi
    if command -v screen >/dev/null 2>&1; then
        while IFS= read -r s; do
            if [[ "$s" =~ ^[0-9]+\.${name}(-[0-9]+)?$ ]]; then printf 'screen:%s\n' "$s"; fi
        done < <(screen -ls 2>/dev/null | sed -n 's/^[[:space:]]*\([0-9][0-9]*\.[^[:space:]]*\)[[:space:]].*/\1/p')
    fi
}

# _dl_box -- the warning banner. Every row is 56 columns wide.
_dl_box() {
    local line red="" off=""
    if [[ -t 1 ]]; then red=$'\033[1;31m'; off=$'\033[0m'; fi
    printf '%s' "$red"
    printf '%56s\n' '' | tr ' ' '#'
    for line in "" \
        "Are you SURE you want to delete this project," \
        "all its configurations and related files?" \
        "Typing its name below also DELETES any git repos" \
        "in ~/Repositories/ that belong to it." \
        "This cannot be undone." ""; do
        printf '# %-52s #\n' "$line"
    done
    printf '%56s\n' '' | tr ' ' '#'
    printf '%s' "$off"
}

# _dl_size PATH -- human size of a folder.
_dl_size() { du -sh -- "$1" 2>/dev/null | cut -f1; }

# run_delete_mode -- the whole command. PROJECT_ARG is NAME or DIR; CONFIRM_NAME is --confirm=NAME.
run_delete_mode() {
    local arg="${PROJECT_ARG:-}" dir name repos_dir real_repos
    [[ -n "$arg" ]] || { err "Usage: mkproj delete NAME|DIR [--confirm=NAME]"; return 2; }
    dir="$(_dl_resolve "$arg")" || return 1
    name="$(basename -- "$dir")"
    repos_dir="${MKPROJ_REPOSITORIES_DIR:-$HOME/Repositories}"
    real_repos="$(realpath -m -- "$repos_dir")"

    # ── Refusals: nothing is listed or changed until these pass ────────────────
    case "$dir" in
        /|"$HOME"|"$(realpath -m -- "$HOME")"|/home|/root|/usr|/etc|/var|/opt|/tmp|/mnt|/ssd-pool)
            err "Refusing to delete a system or home folder: $dir"; return 1 ;;
    esac
    (( $(awk -F/ '{print NF-1}' <<< "$dir") >= 2 )) || { err "Refusing a folder this close to /: $dir"; return 1; }
    [[ -f "$dir/.mkproj" ]] || { err "$dir has no .mkproj marker, so mkproj did not make it. Delete it by hand."; return 1; }
    if [[ "$(jq -r '.protected // false' "$dir/.mkproj" 2>/dev/null || echo false)" == true ]]; then
        err "$name is protected. Run: mkproj unprotect $dir"; return 1
    fi
    if [[ "$PWD" == "$dir" || "$PWD" == "$dir"/* ]]; then
        err "Your shell is inside $dir. Run: cd .. and try again."; return 1
    fi
    local live; live="$(_au_live_sessions "$dir" | tr '\n' ' ')"
    if [[ -n "${live// /}" ]]; then
        err "A live agent session is working in $dir (${live% }). Exit it first."; return 1
    fi

    # ── Inventory ──────────────────────────────────────────────────────────────
    local -a repo_del=() repo_keep=() keep_remotes=() hist_del=() sess_del=() warns=()
    local logical; logical="$(cd -- "$(_dl_candidate "$arg")" && pwd -L)"
    local url path real remote
    declare -A seen=()
    if git -C "$dir" rev-parse --git-dir >/dev/null 2>&1; then
        while IFS= read -r remote; do
            url="$(git -C "$dir" remote get-url --all "$remote" 2>/dev/null | head -1)"
            [[ -n "$url" ]] || continue
            path="${url#file://}"
            if [[ "$path" == /* && -d "$path" ]] && git --git-dir="$path" rev-parse --is-bare-repository 2>/dev/null | grep -qx true; then
                real="$(realpath -- "$path")"
                if [[ "$real" == "$real_repos"/*.git ]]; then
                    if [[ -z "${seen[$real]:-}" ]]; then repo_del+=("$real"); seen[$real]=1; fi
                else
                    repo_keep+=("$remote: $url (a local repo outside $repos_dir, kept)"); keep_remotes+=("$remote")
                fi
            else
                repo_keep+=("$remote: $url (kept; mkproj never touches it)"); keep_remotes+=("$remote")
            fi
        done < <(git -C "$dir" remote 2>/dev/null)
    fi
    path="$real_repos/$name.git"
    if [[ -d "$path" && -z "${seen[$path]:-}" ]] && git --git-dir="$path" rev-parse --is-bare-repository 2>/dev/null | grep -qx true; then
        repo_del+=("$path"); seen[$path]=1
    fi
    local enc p
    for p in "$dir" "$logical"; do
        enc="$HOME/.claude/projects/$(_dl_encode "$p")"
        if [[ -d "$enc" && -z "${seen[$enc]:-}" ]]; then hist_del+=("$enc"); seen[$enc]=1; fi
    done
    local claude_json="$HOME/.claude.json" json_entry=false
    if [[ -f "$claude_json" ]] && jq -e --arg p "$dir" '.projects[$p] != null' "$claude_json" >/dev/null 2>&1; then json_entry=true; fi
    mapfile -t sess_del < <(_dl_sessions "$name")

    # ── Warnings about work that disappears ────────────────────────────────────
    local dirty=0 unpushed=0 resp=0
    if git -C "$dir" rev-parse --git-dir >/dev/null 2>&1; then
        dirty="$(git -C "$dir" status --porcelain 2>/dev/null | wc -l | tr -d ' ')"
        if (( ${#repo_keep[@]} == 0 )); then
            unpushed="$(git -C "$dir" rev-list --count --branches 2>/dev/null || echo 0)"
        else
            unpushed="$(git -C "$dir" rev-list --count --branches --not "--remotes=${keep_remotes[0]}" 2>/dev/null || echo 0)"
        fi
    fi
    [[ ! -d "$dir/responses" ]] || resp="$(find "$dir/responses" -type f 2>/dev/null | wc -l | tr -d ' ')"
    (( dirty == 0 )) || warns+=("$dirty uncommitted change(s) will be lost")
    if (( ${#repo_keep[@]} == 0 && unpushed > 0 )); then warns+=("$unpushed commit(s) exist only here and in the repo being deleted. No copy will remain")
    elif (( unpushed > 0 )); then warns+=("$unpushed commit(s) are not on the kept remote")
    fi
    (( resp == 0 )) || warns+=("responses/ holds $resp private file(s) (session archives, exports). They are gone with the folder")

    # ── The plan ───────────────────────────────────────────────────────────────
    echo ""
    log "Delete plan for $name"
    log "  DELETE folder      : $dir ($(_dl_size "$dir"))"
    for p in "${repo_del[@]}";  do log "  DELETE bare repo   : $p ($(_dl_size "$p"))"; done
    for p in "${hist_del[@]}";  do log "  DELETE chat history: $p ($(_dl_size "$p"))"; done
    [[ "$json_entry" != true ]] || log "  REMOVE entry       : projects[\"$dir\"] in $claude_json (backed up first)"
    for p in "${sess_del[@]}";  do log "  END session        : $p"; done
    for p in "${repo_keep[@]}"; do log "  KEEP remote        : $p"; done
    log "  KEEP               : ~/.bashrc and global hooks (shared by every project)"
    for p in "${warns[@]}"; do warn "  WARNING: $p"; done
    echo ""

    # ── Confirmation ───────────────────────────────────────────────────────────
    local typed=""
    if [[ -n "${CONFIRM_NAME:-}" ]]; then
        [[ "$CONFIRM_NAME" == "$name" ]] || { err "--confirm=$CONFIRM_NAME does not match the project name $name. Nothing deleted."; return 1; }
        typed="$name"
    elif [[ -t 0 && "${YES_MODE:-false}" == false ]]; then
        _dl_box
        echo ""
        printf 'Type the project name (%s) to delete everything above, or anything else to cancel: ' "$name"
        IFS= read -r typed || typed=""
    else
        log "Nothing deleted. To delete without a terminal, add --confirm=$name"
        return 0
    fi
    [[ "$typed" == "$name" ]] || { log "Cancelled. Nothing was deleted."; return 1; }

    # ── Delete: outside traces first, the folder last-but-one, sessions at the end ──
    local failed=false
    if [[ "$json_entry" == true ]]; then
        local tmp; tmp="$(mktemp)"
        if backup_config "$claude_json" && jq --arg p "$dir" 'del(.projects[$p])' "$claude_json" > "$tmp" && jq empty "$tmp"; then
            cat -- "$tmp" > "$claude_json"; log "  removed entry from $claude_json"
        else warn "Could not edit $claude_json; left as it was."; failed=true; fi
        rm -f -- "$tmp"
    fi
    for p in "${hist_del[@]}"; do rm -rf -- "$p"; done
    for p in "${repo_del[@]}"; do rm -rf -- "$p"; done
    rm -rf -- "$dir"
    local cur_tmux=""
    if [[ -n "${TMUX:-}" ]] && command -v tmux >/dev/null 2>&1; then cur_tmux="$(tmux display-message -p '#S' 2>/dev/null || true)"; fi
    for p in "${sess_del[@]}"; do
        case "$p" in
            tmux:*)   [[ "${p#tmux:}" == "$cur_tmux" ]] && { warn "Not ending the tmux session you are in: ${p#tmux:}"; continue; }
                      tmux kill-session -t "=${p#tmux:}" 2>/dev/null || true ;;
            screen:*) screen -S "${p#screen:}" -X quit 2>/dev/null || true ;;
        esac
    done

    # ── Verify: every path must be gone ────────────────────────────────────────
    for p in "$dir" "${hist_del[@]}" "${repo_del[@]}"; do
        if [[ -e "$p" ]]; then err "Still present: $p"; failed=true; fi
    done
    if [[ "$failed" == true ]]; then err "Delete finished with problems. See above."; return 1; fi
    log "Deleted $name and ${#repo_del[@]} repo(s), ${#hist_del[@]} history folder(s), ${#sess_del[@]} session(s)."
}

#!/usr/bin/env bash
# ignore.sh -- the .gitignore lines every project must have, and the one function that adds them.
# New projects get the same lines from templates/claude-code/project/.gitignore. A template edit
# never reaches a .gitignore the user changed, so setup, adopt and update call ignore_ensure.

# PROBE|LINE: LINE is added when git does not ignore PROBE. Every line is also a commit block
# (.githooks rejects ignored paths), so list only paths nobody commits on purpose.
IGNORE_REQUIRED=(
    'responses/x|responses/'
    'backups/x|**/backups/'
    '.env|.env'
    '.env.local|.env.*'
    'secrets/x|secrets/'
    '.venv/x|.venv/'
    'x.pyc|*.pyc'
    '__pycache__/x|__pycache__/'
    '.mkproj|.mkproj'
    '.claude/worktrees/x/x|.claude/worktrees/'
    '.codex/worktrees/x/x|.codex/worktrees/'
    '.worktrees/x/x|.worktrees/'
    '.claude/settings.local.json|.claude/settings.local.json'
    '.claude/private-identifiers.txt|.claude/private-identifiers.txt'
    '.claude/agent-memory-local/x|.claude/agent-memory-local/'
    'CLAUDE.local.md|CLAUDE.local.md'
    'AGENTS.override.md|AGENTS.override.md'
    '.codex/auth.json|.codex/auth.json'
    '.codex/history.jsonl|.codex/history.jsonl'
    '.codex/sessions/x|.codex/sessions/'
    '.codex/log/x|.codex/log/'
    'x.pem|*.pem'
    'x.key|*.key'
    'x.p12|*.p12'
    'x.pfx|*.pfx'
    'x.ppk|*.ppk'
    'id_rsa|id_rsa'
    'id_ecdsa|id_ecdsa'
    'id_ed25519|id_ed25519'
    '.netrc|.netrc'
    'tNEXT-SESSION.md|/t[A-Z]*'
)

# _ignore_covered DIR PROBE LINE  True when a .gitignore in the project ignores PROBE.
# .git/info/exclude and the user's global excludes do not count: a clone does not get them.
_ignore_covered() {
    local dir="$1" probe="$2" line="$3" hit pattern
    if ! git -C "$dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        grep -qxF -- "$line" "$dir/.gitignore" 2>/dev/null
        return
    fi
    if grep -qxF -- "$line" "$dir/.gitignore" 2>/dev/null; then return 0; fi
    # Output: SOURCE:LINE:PATTERN<TAB>PATH. A "!" pattern means the path is not ignored.
    hit="$(git -C "$dir" -c core.excludesFile=/dev/null check-ignore -v --no-index -- "$probe" 2>/dev/null || true)"
    pattern="${hit#*:*:}"
    [[ -n "$hit" && "${hit%%:*}" == *.gitignore && "$pattern" != '!'* ]]
}

# ignore_ensure DIR  Appends the missing lines to DIR/.gitignore after a verified backup.
# A line that matches a tracked file is reported and not added: it would block commits of that file.
ignore_ensure() {
    local dir="$1" gi="$1/.gitignore" entry probe line tracked
    local -a missing=()
    if [[ -L "$gi" ]]; then warn "  .gitignore is a symlink, not changed: $gi"; return 0; fi
    for entry in "${IGNORE_REQUIRED[@]}"; do
        probe="${entry%%|*}"; line="${entry#*|}"
        if _ignore_covered "$dir" "$probe" "$line"; then continue; fi
        tracked="$(git -C "$dir" ls-files -c -i -x "$line" -x '!.env.example' 2>/dev/null | head -n 3 | paste -sd' ' - || true)"
        if [[ -n "$tracked" ]]; then
            warn "  .gitignore: '$line' not added, git tracks: $tracked"
            warn "    If it is private: git rm --cached FILE, then add the line. Change any secret that was pushed."
            continue
        fi
        missing+=("$line")
        if [[ "$line" == '.env.*' ]]; then missing+=('!.env.example'); fi
    done
    if (( ${#missing[@]} == 0 )); then return 0; fi
    backup_config "$gi" || return 1
    if [[ -s "$gi" && -n "$(tail -c 1 -- "$gi")" ]]; then printf '\n' >> "$gi"; fi
    {
        if [[ -s "$gi" ]]; then printf '\n'; fi
        printf '# Private and worktree paths (added by mkproj)\n'
        printf '%s\n' "${missing[@]}"
    } >> "$gi"
    log "  .gitignore: added ${#missing[@]} line(s): ${missing[*]}"
}

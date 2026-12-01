#!/usr/bin/env bash
# agent.sh -- agent choice (claude|codex|none) gates what gets installed (TODO-D)
#
#   claude  installs CLAUDE.md and the .claude/ tree, not AGENTS.md
#   codex   installs AGENTS.md, not CLAUDE.md and not the Claude-only .claude/
#           hooks, rules, skills, settings.json, protected-branches
#   none    agent-neutral: installs everything (also the value when unset)
#
# The choice is persisted as "agent" in .mkproj.

# agent_allows REL AGENT -- returns 0 when REL belongs to the agent's install set.
agent_allows() {
    local rel="$1" agent="${2:-none}"
    case "$agent" in
        claude)
            if [[ "$rel" == AGENTS.md ]]; then return 1; fi ;;
        codex)
            case "$rel" in
                CLAUDE.md|.claude/hooks/*|.claude/rules/*|.claude/skills/*|\
                .claude/settings.json|.claude/protected-branches) return 1 ;;
            esac ;;
    esac
    return 0
}

# install_agent -- the agent that gates a new install (from --agent / the prompt).
install_agent() {
    case "${LAUNCH_AGENT:-none}" in
        claude|codex) printf '%s\n' "$LAUNCH_AGENT" ;;
        *)            printf 'none\n' ;;
    esac
}

# _stdin_is_interactive -- separate function so tests can override it.
_stdin_is_interactive() { [[ -t 0 ]]; }

# _infer_agent_choice PROJECT_DIR -- echoes 1|2|3 (claude|codex|none) from files on disk.
_infer_agent_choice() {
    local d="$1" has_c=false has_a=false
    if [[ -f "$d/CLAUDE.md" ]]; then has_c=true; fi
    if [[ -f "$d/AGENTS.md" ]]; then has_a=true; fi
    if [[ "$has_c" == true && "$has_a" == false ]]; then printf '1\n'
    elif [[ "$has_c" == false && "$has_a" == true ]]; then printf '2\n'
    else printf '3\n'
    fi
}

# resolve_agent PROJECT_DIR
# Sets PROJECT_AGENT. Precedence: --agent=X on the command line, then the value
# persisted in .mkproj, then a prompt. Without a terminal (or with --yes) an
# unset agent is an error: the function never waits for input that cannot come.
# Persists the result when .mkproj exists; adopt/stamp persist on creation.
resolve_agent() {
    local dir="$1" persisted cli="" choice
    PROJECT_AGENT=""
    persisted="$(registry_agent "$dir")"
    case "${LAUNCH_AGENT:-ask}" in
        claude|codex|none) cli="$LAUNCH_AGENT" ;;
    esac
    if [[ -n "$cli" ]]; then
        PROJECT_AGENT="$cli"
        if [[ -n "$persisted" && "$persisted" != "$cli" ]]; then
            warn "  agent changed for $dir: $persisted -> $cli"
        fi
    elif [[ -n "$persisted" ]]; then
        PROJECT_AGENT="$persisted"
        return 0
    elif [[ "${YES_MODE:-false}" == true ]] || ! _stdin_is_interactive; then
        err "Agent is not set for $dir. Pass --agent=claude|codex|none, or run interactively to be asked."
        return 1
    else
        printf '\nAgent for %s decides which directive files, hooks and rules are managed.\n' "$dir"
        read_choice choice "  Agent 1) claude 2) codex 3) none [$(_infer_agent_choice "$dir")]: " \
            "$(_infer_agent_choice "$dir")" 123 || return 1
        case "$choice" in 1) PROJECT_AGENT=claude ;; 2) PROJECT_AGENT=codex ;; *) PROJECT_AGENT=none ;; esac
    fi
    if registry_exists "$dir" && [[ "$persisted" != "$PROJECT_AGENT" ]]; then
        registry_set_agent "$dir" "$PROJECT_AGENT"
    fi
    return 0
}

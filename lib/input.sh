#!/usr/bin/env bash
readonly MKPROJ_NAME_MAX=64
readonly MKPROJ_PATH_MAX=2048

validate_name() {
    local LC_ALL=C name="$1"
    if (( ${#name} < 1 || ${#name} > MKPROJ_NAME_MAX )); then
        err "Project name must contain 1-$MKPROJ_NAME_MAX ASCII characters."
        return 1
    fi
    if [[ ! "$name" =~ ^[a-z][a-z0-9_-]*$ ]]; then
        err "Project name must start with a-z and contain only a-z, 0-9, and hyphen (older names may also have an underscore)."
        return 1
    fi
    if [[ "$name" == *- ]]; then
        err "Project name must not end with a hyphen."
        return 1
    fi
    if [[ "$name" == *--* ]]; then
        err "Project name must not contain consecutive hyphens."
        return 1
    fi
    case "$name" in
        and|as|assert|async|await|break|class|continue|def|del|elif|else|except|finally|for|from|global|if|import|in|is|lambda|nonlocal|not|or|pass|raise|return|try|while|with|yield)
            err "Project name must not be a Python reserved keyword."
            return 1 ;;
    esac
}

# validate_new_name NAME -- the rule for a project name created now (setup).
# Folder, repo and project names are kebab-case: lowercase a-z, 0-9 and single hyphens. An underscore
# is refused. validate_name still accepts one, so projects made earlier keep working with every other
# command. The Python package under src/ is the name with hyphens turned into underscores.
validate_new_name() {
    validate_name "$1" || return 1
    if [[ "$1" == *_* ]]; then
        err "Project names use hyphens, not underscores. Try: ${1//_/-}"
        return 1
    fi
}

parse_args() {
    MODE=setup
    PROJECT_ARG=""
    HAS_PROJECT_ARG=false
    LAUNCH_AGENT=ask
    LAUNCH_CLIENT=cli    # cli: start the agent in a terminal. desktop: print the folder, start nothing.
    MUX=ask
    NO_GLOBAL=false
    INSTALL_KEYBINDINGS=false
    SCAN_DIR=""
    CONFIRM_NAME=""
    YES_MODE=false
    QUIET=false
    VERBOSE=false
    SAFE_MODE=false
    MIGRATE_APPLY=false
    MIGRATE_PORCELAIN=false
    PRIVACY_SCAN=false
    FORCE_FILE=""
    ACCEPT_FILE=""
    TEMPLATE_NAME=""
    HOOKS_FLAG=false
    HOOKS_SETTINGS=""
    MIN_AGE_DAYS=60
    MIN_AGE_SEEN=false
    EXCLUDE_NAMES=()
    local arg mode_seen=false agent_seen=false mux_seen=false next_is_force=false next_is_file=false next_is_template=false
    local next_is_age=false next_is_exclude=false

    # Accept bare command words as the first arg (e.g. mkproj update DIR).
    # Normalize to the --option form so the rest of the loop is unchanged.
    if [[ $# -gt 0 && "$1" != -* ]]; then
        # "mkproj audit --help" asks for help; it is not a second command mode.
        for arg in "${@:2}"; do
            case "$arg" in --help|-h|--usage) set -- --help; break ;; esac
        done
        case "$1" in
            update)   set -- --update        "${@:2}" ;;
            check)    set -- --check         "${@:2}" ;;
            report)   set -- --report        "${@:2}" ;;
            accept)   set -- --accept        "${@:2}" ;;
            scan)     set -- --scan          "${@:2}" ;;
            status)   set -- --status        "${@:2}" ;;
            pending)  set -- --pending       "${@:2}" ;;
            adopt)    set -- --adopt         "${@:2}" ;;
            migrate)  set -- --migrate       "${@:2}" ;;
            reap)     set -- --reap          "${@:2}" ;;
            rename-prefix) set -- --rename-prefix "${@:2}" ;;
            restore)  set -- --restore-infra "${@:2}" ;;
            dedupe-md) set -- --dedupe-md    "${@:2}" ;;
            audit)    set -- --audit         "${@:2}" ;;
            protect)  set -- --protect       "${@:2}" ;;
            unprotect) set -- --unprotect    "${@:2}" ;;
            connect)  set -- --connect       "${@:2}" ;;
            delete)   set -- --delete        "${@:2}" ;;
            tiers)    set -- --list-tiers    "${@:2}" ;;
            test)     set -- --test          "${@:2}" ;;
            diagnose) set -- --doctor        "${@:2}" ;;
            preview)  set -- --dry-run       "${@:2}" ;;
            version)  set -- --version       "${@:2}" ;;
            help)     set -- --help          "${@:2}" ;;
        esac
    fi

    for arg in "$@"; do
        # Handle values for --force-file and --file
        if [[ "$next_is_force" == true ]]; then
            FORCE_FILE="$arg"
            next_is_force=false
            continue
        fi
        if [[ "$next_is_file" == true ]]; then
            ACCEPT_FILE="$arg"
            next_is_file=false
            continue
        fi
        if [[ "$next_is_template" == true ]]; then
            TEMPLATE_NAME="$arg"
            next_is_template=false
            continue
        fi
        if [[ "$next_is_age" == true ]]; then
            if [[ ! "$arg" =~ ^[0-9]{1,5}$ ]]; then
                err "--min-age-days requires a whole number of days (0-99999)."; return 1
            fi
            MIN_AGE_DAYS=$((10#$arg)); MIN_AGE_SEEN=true
            next_is_age=false
            continue
        fi
        if [[ "$next_is_exclude" == true ]]; then
            if [[ ! "$arg" =~ ^[A-Za-z0-9._-]+$ || "$arg" == . || "$arg" == .. ]]; then
                err "--exclude requires a plain folder name (letters, digits, dot, underscore, hyphen)."; return 1
            fi
            EXCLUDE_NAMES+=("$arg")
            next_is_exclude=false
            continue
        fi
        case "$arg" in
            --help|-h|--usage|--test|--doctor|--diagnose|--dry-run|--update|--scan|--status|\
            --pending|--adopt|--migrate|--version|--safe-update|--check|--report|--accept|\
            --restore-infra|--list-tiers|--list-templates|--reap|--rename-prefix|--dedupe-md|\
            --audit|--protect|--unprotect|--connect|--delete)
                [[ "$mode_seen" == false ]] || { err "Choose one command mode."; return 1; }
                mode_seen=true
                case "$arg" in
                    --help|-h|--usage)      MODE=help ;;
                    --test)                 MODE=test ;;
                    --doctor|--diagnose)     MODE=doctor ;;
                    --dry-run)              MODE=dry-run ;;
                    --update)               MODE=update ;;
                    --scan)                 MODE=scan ;;
                    --status)               MODE=status ;;
                    --pending)              MODE=pending ;;
                    --adopt)                MODE=adopt ;;
                    --version)              MODE=version ;;
                    --safe-update)          MODE=safe-update ;;
                    --check)                MODE=check ;;
                    --report)               MODE=report ;;
                    --accept)               MODE=accept ;;
                    --restore-infra)        MODE=restore-infra ;;
                    --list-tiers)           MODE=list-tiers ;;
                    --list-templates)       MODE=list-templates ;;
                    --migrate)              MODE=migrate ;;
                    --reap)                 MODE=reap ;;
                    --rename-prefix)        MODE=rename-prefix ;;
                    --dedupe-md)            MODE=dedupe-md ;;
                    --audit)                MODE=audit ;;
                    --protect)              MODE=protect ;;
                    --unprotect)            MODE=unprotect ;;
                    --connect)              MODE=connect ;;
                    --delete)               MODE=delete ;;
                esac ;;
            --agent=claude|--agent=codex|--agent=none|--agent=claude-desktop|--agent=codex-desktop)
                [[ "$agent_seen" == false ]] || { err "Duplicate agent option."; return 1; }
                LAUNCH_AGENT="${arg#--agent=}"; agent_seen=true
                # A desktop app reads the same project files as its CLI, so only the launch step differs.
                case "$LAUNCH_AGENT" in
                    *-desktop) LAUNCH_CLIENT=desktop; LAUNCH_AGENT="${LAUNCH_AGENT%-desktop}" ;;
                esac ;;
            --mux=tmux|--mux=screen|--mux=bash)
                [[ "$mux_seen" == false ]] || { err "Duplicate --mux option."; return 1; }
                MUX="${arg#--mux=}"; mux_seen=true ;;
            --no-global)
                [[ "$NO_GLOBAL" == false ]] || { err "Duplicate --no-global."; return 1; }
                NO_GLOBAL=true ;;
            --keybindings)   INSTALL_KEYBINDINGS=true ;;
            --yes|-y)        YES_MODE=true ;;
            --quiet|-q)      QUIET=true ;;
            --verbose|-v)    VERBOSE=true ;;
            --safe)          SAFE_MODE=true ;;
            --apply)         MIGRATE_APPLY=true ;;
            --porcelain)     MIGRATE_PORCELAIN=true ;;
            --privacy)       PRIVACY_SCAN=true ;;
            --hooks)         HOOKS_FLAG=true ;;
            --force-file)    next_is_force=true ;;
            --file)          next_is_file=true ;;
            --template)      next_is_template=true ;;
            --confirm=*)
                [[ -z "$CONFIRM_NAME" ]] || { err "Duplicate --confirm."; return 1; }
                CONFIRM_NAME="${arg#--confirm=}"
                [[ -n "$CONFIRM_NAME" ]] || { err "--confirm needs the project name: --confirm=NAME"; return 1; } ;;
            --min-age-days)  next_is_age=true ;;
            --exclude)       next_is_exclude=true ;;
            -*)
                err "Unknown option: $arg. Use --help."; return 1 ;;
            *)
                [[ -n "$arg" ]] || { err "Empty argument not allowed."; return 1; }
                [[ "$HAS_PROJECT_ARG" == false ]] || { err "Only one project name/path is allowed."; return 1; }
                PROJECT_ARG="$arg"; HAS_PROJECT_ARG=true ;;
        esac
    done

    # Handle dangling value flags
    [[ "$next_is_force" == false ]]    || { err "--force-file requires a file path argument."; return 1; }
    [[ "$next_is_file" == false ]]     || { err "--file requires a file path argument."; return 1; }
    [[ "$next_is_template" == false ]] || { err "--template requires a template name argument."; return 1; }
    [[ "$next_is_age" == false ]]      || { err "--min-age-days requires a number of days."; return 1; }
    [[ "$next_is_exclude" == false ]]  || { err "--exclude requires a folder name."; return 1; }

    if [[ "$MODE" == help || "$MODE" == test || "$MODE" == version ]]; then
        # --test --template NAME runs the self-test on one template.
        local _allowed=1
        if [[ "$MODE" == test && -n "$TEMPLATE_NAME" ]]; then _allowed=3; fi
        (( $# == _allowed )) || { err "This mode takes no additional arguments."; return 1; }
    fi
    if [[ "$MODE" == doctor && ( "$agent_seen" == true || "$NO_GLOBAL" == true ) ]]; then
        err "diagnose takes only an optional project name."; return 1
    fi
    if [[ "$HOOKS_FLAG" == true && "$MODE" != doctor ]]; then
        err "--hooks is only valid with diagnose."; return 1
    fi
    # diagnose --hooks [SETTINGS_JSON], or diagnose with a path to an existing file.
    if [[ "$MODE" == doctor && ( "$HOOKS_FLAG" == true || ( "$HAS_PROJECT_ARG" == true && -f "$PROJECT_ARG" ) ) ]]; then
        MODE=diagnose-hooks
        HOOKS_SETTINGS="$PROJECT_ARG"
        PROJECT_ARG=""
        HAS_PROJECT_ARG=false
    fi
    if [[ -n "$FORCE_FILE" && "$MODE" != update ]]; then
        err "--force-file is only valid with --update."; return 1
    fi
    if [[ "$MIGRATE_PORCELAIN" == true && "$MODE" != migrate && "$MODE" != audit ]]; then
        err "--porcelain is only valid with migrate or audit."; return 1
    fi
    if [[ "$PRIVACY_SCAN" == true && "$MODE" != scan ]]; then
        err "--privacy is only valid with scan."; return 1
    fi
    if [[ -n "$CONFIRM_NAME" && "$MODE" != delete ]]; then
        err "--confirm is only valid with delete."; return 1
    fi
    if [[ "$MODE" == delete && "$HAS_PROJECT_ARG" == false ]]; then
        err "delete needs a project name or folder: mkproj delete NAME"; return 1
    fi
    if [[ "$MIN_AGE_SEEN" == true && "$MODE" != reap ]]; then
        err "--min-age-days is only valid with reap."; return 1
    fi
    if (( ${#EXCLUDE_NAMES[@]} )) && [[ "$MODE" != rename-prefix && "$MODE" != audit ]]; then
        err "--exclude is only valid with rename-prefix or audit."; return 1
    fi
    if [[ "$MIGRATE_APPLY" == true && "$MODE" != migrate && "$MODE" != dedupe-md && "$MODE" != reap && "$MODE" != rename-prefix ]]; then
        err "--apply is only valid with migrate, dedupe-md, reap or rename-prefix."; return 1
    fi
    if [[ -n "$FORCE_FILE" && "$YES_MODE" == true ]]; then
        err "--force-file cannot be combined with --yes."; return 1
    fi
    if [[ "$MODE" == accept && -z "$ACCEPT_FILE" ]]; then
        err "--accept requires --file REL_PATH."; return 1
    fi

    # Translate update --safe into safe-update mode
    if [[ "$MODE" == update && "$SAFE_MODE" == true ]]; then
        MODE=safe-update
    fi

    # scan/status/pending/check/safe-update/report/restore-infra/list-tiers
    # accept a dir arg (not validated as a project name)
    case "$MODE" in
        scan|status|pending|check|safe-update|report|restore-infra|list-tiers|migrate|reap|rename-prefix|dedupe-md|audit|protect|unprotect|connect)
            if [[ "$HAS_PROJECT_ARG" == true ]]; then
                SCAN_DIR="$PROJECT_ARG"
                HAS_PROJECT_ARG=false
                PROJECT_ARG=""
            fi
            # Use `if` not `&& SCAN_DIR=...`; an `&&` that fails its test returns
            # non-zero, which becomes parse_args's status under set -e. (G-003 Bug A)
            if [[ -z "$SCAN_DIR" ]]; then SCAN_DIR="$PWD"; fi
            ;;
    esac
}
validate_cli_args() { parse_args "$@"; }

validate_project_path() {
    local LC_ALL=C path="$1"
    if (( ${#path} > MKPROJ_PATH_MAX )); then
        err "Project path exceeds the $MKPROJ_PATH_MAX-byte application limit."
        return 1
    fi
    if [[ "$path" =~ [[:cntrl:]] ]]; then
        err "Project path must not contain control characters."
        return 1
    fi
    if [[ ( -e "$path" || -L "$path" ) && ! -d "$path" ]]; then
        err "Project path exists but is not a directory."
        return 1
    fi
}

# Detect overflow with a bounded read; never truncate an answer into validity.
read_choice() {
    local -n choice_target="$1"
    local prompt="$2" default="$3" allowed="$4"
    local LC_ALL=C reply discard
    while true; do
        reply=""
        if ! IFS= read -r -n 2 -p "$prompt" reply; then
            err "Input ended before a complete answer; aborted."
            return 1
        fi
        if (( ${#reply} > 1 )); then
            while IFS= read -r -n 1024 discard && (( ${#discard} == 1024 )); do :; done
            err "Enter one of [$allowed], or press Enter for $default."
            continue
        fi
        [[ -n "$reply" ]] || reply="$default"
        if [[ "$allowed" == *"$reply"* ]]; then
            choice_target="${reply,,}"
            return 0
        fi
        err "Enter one of [$allowed], or press Enter for $default."
    done
}

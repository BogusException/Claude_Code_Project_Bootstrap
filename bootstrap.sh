#!/usr/bin/env bash
# bootstrap.sh — project-bootstrap
# Usage: cd ~/Projects && mkproj <name>
set -euo pipefail

BOOTSTRAP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATES_DIR="$BOOTSTRAP_DIR/templates"
TEMPLATE_NAME=""    # set in initialize(); empty = prompt user
TEMPLATE_DIR=""     # set in initialize() after TEMPLATE_NAME is resolved
MODULE_NAME=""      # derived from PROJECT_NAME (hyphens -> underscores)
SKILL_NAME=""       # derived from PROJECT_NAME (cc-/cx- prefix dropped, underscores -> hyphens)
MKPROJ_VERSION="3.10.2"
INSTALL_KEYBINDINGS=false
TEST_MODE=false
SETUP_LOCAL_REPO=false
BARE_REPO=""
SAFE_MODE=false
MIGRATE_APPLY=false
PRIVACY_SCAN=false
CHECK_MODE=false
REPORT_MODE=false
FORCE_FILE=""
ACCEPT_FILE=""
RESTORE_INFRA_MODE=false
LIST_TIERS_MODE=false

# ─── Colours ──────────────────────────────────────────────────────────────────
GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
log()  { printf "${GREEN}[bootstrap]${NC} %s\n" "$*"; }
warn() { printf "${YELLOW}[bootstrap]${NC} %s\n" "$*"; }
err()  { printf "${RED}[bootstrap]${NC} %s\n" "$*" >&2; }

source "$BOOTSTRAP_DIR/lib/input.sh"
source "$BOOTSTRAP_DIR/lib/config.sh"
source "$BOOTSTRAP_DIR/lib/runtime.sh"
source "$BOOTSTRAP_DIR/lib/diagnose.sh"
source "$BOOTSTRAP_DIR/lib/registry.sh"
source "$BOOTSTRAP_DIR/lib/ignore.sh"
source "$BOOTSTRAP_DIR/lib/update.sh"
source "$BOOTSTRAP_DIR/lib/privacy.sh"
source "$BOOTSTRAP_DIR/lib/reap.sh"
source "$BOOTSTRAP_DIR/lib/rename.sh"
source "$BOOTSTRAP_DIR/lib/defaults.sh"
source "$BOOTSTRAP_DIR/lib/agent.sh"
source "$BOOTSTRAP_DIR/lib/dedupe.sh"
source "$BOOTSTRAP_DIR/lib/audit.sh"
source "$BOOTSTRAP_DIR/lib/connect.sh"
source "$BOOTSTRAP_DIR/lib/delete.sh"
CREATED_FILES=()
TEST_ROOT=""
TEST_PARENT=""
CURRENT_PHASE=initialize
usage() {
    local pager=""
    [[ -t 1 ]] && command -v less >/dev/null && pager="less -F"
    _usage_text | ${pager:-cat}
}
_usage_text() {
cat <<'MANPAGE'
NAME
       mkproj - bootstrap and maintain Claude Code Python projects

SYNOPSIS
       mkproj [--no-global] [--agent=claude|codex|claude-desktop|codex-desktop|none] [--mux=tmux|screen|bash] [--keybindings] NAME
       mkproj accept  DIR --file REL_PATH
       mkproj adopt   [NAME]
       mkproj audit   [DIR] [--quiet] [--porcelain] [--exclude NAME]...
       mkproj check   [DIR]
       mkproj connect [DIR] [--agent=claude|codex|claude-desktop|codex-desktop|none]
       mkproj dedupe-md [DIR] [--apply]
       mkproj delete  NAME|DIR [--confirm=NAME]
       mkproj diagnose [NAME]
       mkproj diagnose --hooks [SETTINGS_JSON]
       mkproj help
       mkproj migrate [DIR] [--apply]
       mkproj pending [DIR]
       mkproj preview [--no-global] [--agent=claude|codex|claude-desktop|codex-desktop|none] [NAME]
       mkproj protect [DIR]
       mkproj reap    [DIR] [--apply] [--min-age-days N]
       mkproj rename-prefix [DIR] [--apply] [--exclude NAME]...
       mkproj report  [DIR]
       mkproj restore [DIR]
       mkproj scan    [DIR]
       mkproj scan    --privacy [DIR]
       mkproj status  [DIR]
       mkproj test
       mkproj tiers   [DIR]
       mkproj unprotect [DIR]
       mkproj update  [DIR] [--force-file REL_PATH]
       mkproj update  [DIR] --safe
       mkproj version

       All commands also accept the legacy --option form (--update, --check,
       --scan, --doctor, --dry-run, etc.) for backward compatibility.

DESCRIPTION
       mkproj bootstraps a complete Claude Code Python project from an empty
       directory and maintains it over time. On first run it creates a git
       repository, Python virtual environment, CLAUDE.md, AGENTS.md, hook
       scripts, permission rules, and project structure. It records every
       installed file in a .mkproj marker so future runs can update them
       safely.

       Subsequent runs (--update, --scan) compare each installed file against
       the current template. Files you have not touched are updated silently.
       Files you have edited are left alone. Files where both you and the
       template changed are presented one at a time for a manual decision.

       Every tracked file has a tier: directive, infrastructure, or optional.
       Tiers control how deletions and conflicts are handled. See TIERS below.

FILE TIERS
       directive
              Files that directly control agent behavior: CLAUDE.md, AGENTS.md.
              mkproj never auto-updates these. Deletions are flagged as errors.
              Conflicts require a human decision. Use --report to get the full
              picture and --force-file to override after deliberate review.

       infrastructure
              Hooks, settings, git-hooks, and rules. Safe to auto-update when
              you have not modified them. Deletions are flagged with a warning
              and can be restored with --restore-infra.

       optional
              Docs, task stubs, example files, run/test scripts. If you delete
              an optional file, mkproj stops tracking it silently and never
              reinstalls it.

OPTIONS
       --no-global
              Skip changes to ~/.bashrc, ~/.claude/settings.json, and global
              hooks. Useful when running in CI or on shared machines.

       --agent=claude|codex|claude-desktop|codex-desktop|none
              Choose the agent for the project. Default: ask. The desktop
              values write the same files as claude or codex but start
              nothing: mkproj prints the folder to open in the app. The choice gates
              what mkproj installs and manages, and is stored as "agent" in
              .mkproj. claude: CLAUDE.md and .claude/ (no AGENTS.md). codex:
              AGENTS.md (no CLAUDE.md, no Claude hooks, rules, skills or
              settings.json). none: everything. With update, scan or adopt the
              stored value is used; if none is stored, mkproj asks, or fails
              when there is no terminal (pass --agent=X to answer it).

       --mux=tmux|screen|bash
              Where the agent runs. Default: ask, with tmux as the answer for
              Enter. The session title is the project name. Without a
              terminal (or with --yes) mkproj uses tmux, else screen, else
              bash. The question comes just before the final review.

       --keybindings
              Install ~/.claude/keybindings.json from the bundled template.
              Default: off. Keybindings are personal; use this flag only on
              machines where you want the managed defaults.

       --safe
              Apply only infrastructure-tier auto-updates. Never touches
              directive files. Only valid with the update command.
              Equivalent to the legacy --safe-update mode.

       --dry-run
              Alias for the preview command. Show what would be created or
              changed without writing anything.

       --yes, -y
              Accept all non-conflict updates without prompting. On conflicts,
              automatically keeps the existing file (safe default). Has no
              effect on directive conflicts, which always require human review.

       --quiet, -q
              Suppress informational output. Errors and conflict prompts are
              still shown.

       --verbose, -v
              Show every file decision including up-to-date skips.

       --force-file REL_PATH
              Force a specific file to be updated from template, even if it is
              a directive or has user edits. Only valid with --update. Cannot
              be combined with --yes. The relative path must match the
              project-relative install path (e.g. CLAUDE.md or
              .claude/hooks/auto-commit.sh).

       --file REL_PATH
              Specify a single file for --accept. Required when using --accept.

MODES
       (default)
              Bootstrap a new project in the current directory or NAME.

       update [DIR] [--force-file REL_PATH]
              Update an existing mkproj project. DIR defaults to the current
              directory. Compares every tracked file against its template and
              applies the decision table. Respects tier rules: directive files
              are never silently overwritten.

       update [DIR] --safe
              Apply only infrastructure-tier auto-update decisions. Never
              touches directive files. Never restores deleted optionals. If
              directive problems exist, prints them and exits non-zero even if
              infrastructure updates succeeded. Also adds missing .gitignore
              lines, unless scan would skip the project.

       check [DIR]
              Read-only. Walk all tracked files and report:
                - directive files that are missing or have conflicts  (ERROR)
                - infrastructure files out of sync or deleted         (WARNING)
                - optional deleted files are completely silent
              No writes. Exit 0 if clean, 1 if warnings, 2 if errors.

       report [DIR]
              Write mkproj-issues-YYYYMMDD-HHMMSS.md to the project directory.
              Contains one section per issue with severity, tier, risk summary,
              and exact commands to fix or accept each file.

       accept DIR --file REL_PATH
              Mark a file as "user version accepted" in .mkproj by updating
              the stored template hash to current. Resolves a conflict without
              overwriting. This is the "keep mine, stop flagging" operation.

       restore [DIR]
              Restore any infrastructure-tier files that were deleted. Does
              not touch directive or optional files. Always interactive --
              shows the list before writing. The --yes flag has no effect here.

       tiers [DIR]
              Print a table of all tracked files with their tier, current
              status, and last-updated timestamp.

       scan --privacy [DIR]
              Read-only privacy sweep. Greps every tracked file in each managed
              project under DIR for the patterns in that project's
              .claude/private-identifiers.txt. Prints file:line per hit and
              never prints the matched text. Exit 0 if clean, 2 if any hit.

       scan [DIR]
              Recursively find and update all mkproj projects under DIR.
              DIR defaults to the current directory. Skips .git/, .venv/,
              node_modules/, and __pycache__/. Presents non-managed Claude
              Code projects separately and offers to adopt them. Adds missing
              private and worktree paths to each .gitignore (backup first).
              Skips a project that is protected, has uncommitted changes, or
              has a live claude or codex session, and writes nothing there.
              Agent worktrees are not listed. Exits 1 and names the project
              when a file needs review or could not be written.

       status [DIR]
              Read-only scan: print one line per project showing its installed
              mkproj version vs the current tool version and a file change
              summary. No files are written. Exit code 2 if any project has
              pending updates or conflicts.

       pending [DIR]
              Find all deferred decisions across projects under DIR and
              present them interactively one by one.

       adopt [NAME]
              Enroll an existing Claude Code project (one with .claude/ or
              CLAUDE.md but no .mkproj) into mkproj management. Adds missing
              private and worktree paths to .gitignore (backup first) and
              changes no other existing file. Creates .mkproj recording the
              current state.

       migrate [DIR] [--apply]
              Upgrade a v2.x .mkproj registry to v3 format. Dry-run by default:
              prints a classification table (unchanged / template_changed /
              user_edit / both_changed / gone_on_disk / orphan) and tier
              assignments for every tracked file without writing. Pass --apply
              to stamp tier fields, refresh unchanged template hashes, and bump
              the stored mkproj_version. Never touches project files -- only
              .mkproj changes.

       reap [DIR] [--apply] [--min-age-days N]
              Offer removal of unused optional template files. A file is a
              candidate when the project is at least N days old (default 60,
              counted from installed_at in .mkproj), the file is tier
              optional, its on-disk hash still equals the template hash it
              was installed from, and no tracked file mentions its name.
              Dry-run by default. --apply copies each file to
              DIR/backups/reap-TIMESTAMP/, verifies the copy, writes a line
              to responses/internal/migration-changelog-NAME.txt, then
              deletes the file. Git state is not changed.

       rename-prefix [DIR] [--apply] [--exclude NAME]...
              Walk DIR (default: current directory) and propose renaming each
              project folder to carry cc- (Claude Code), cx- (Codex) or no
              prefix (other). The agent comes from the "agent" field in
              .mkproj, else from CLAUDE.md versus AGENTS.md. Each rename also
              updates the old folder path inside .venv, .mkproj, the origin
              URL (and the bare repo name) when it is ~/Repositories/OLD.git,
              and .claude/settings.json. Dry-run by default. --apply asks for
              confirmation per rename on stdin (no input means no). Projects
              with a dirty git tree or a running mkproj lock are never
              renamed. auto-brain and arkitekton are excluded by default;
              --exclude adds more names.

       audit [DIR] [--quiet] [--porcelain] [--exclude NAME]...
              Fleet audit, report only. DIR is one project or a folder that
              holds many (default: current directory). One line per finding:
              UNMANAGED (no .mkproj), DRIFT (older mkproj version), RENAME
              (folder name does not match cc-/cx-), AMBIGUOUS, NOAGENT. A
              BLOCKED line says why a project could not be changed later:
              uncommitted changes, a live claude or codex session, a held
              lock, or not a git repository. PROTECTED marks a project that
              is never changed. A finding the user declined earlier shows the
              date and is asked again on apply. --quiet prints finding lines
              only, so a clean run prints nothing. --porcelain prints
              STATUS, NAME and DETAIL separated by tabs. Exit 0 if clean, 2
              if there are findings. Nothing is written.

       protect [DIR], unprotect [DIR]
              Mark a project as protected, or remove the mark. Audit reports
              a protected project and never changes it. The mark is stored in
              .mkproj, or in ~/.local/state/mkproj/ledger.json when the
              project has no .mkproj.

       dedupe-md [DIR] [--apply]
              Find the vestigial one of CLAUDE.md / AGENTS.md. If only one
              differs from every known template default, the other is
              removable. If both are defaults, the stored agent decides; with
              no agent stored nothing is removable. Dry-run by default.
              --apply logs each action to
              responses/internal/migration-changelog-<project>.txt, then backs
              the file up in backups/ (verified copy), then deletes it. Symlinked
              files are never touched.

       connect [DIR] [--agent=claude|codex|none]
              Write connect.ps1 (Windows PowerShell 5.1 and 7) and connect.sh
              (Linux, macOS) into the project. Each script runs ssh to this
              host, then opens or re-attaches to a screen session named
              NAME-rc that runs the agent in the project folder: claude
              remote-control (codex: codex). Setup does this for every new
              project; run connect for an older project, or again after the
              host, the user or the folder name changes. The host and user come
              from ~/.config/mkproj/remote.conf (created from this machine on
              first use; MKPROJ_REMOTE_HOST and MKPROJ_REMOTE_USER override).
              The scripts name the host, so they are listed in the project
              .gitignore. A script you edited is backed up to
              backups/connect-TIMESTAMP/ before it is replaced.

       delete NAME|DIR [--confirm=NAME]
              Delete a project that mkproj made, and every trace outside its
              folder: the bare repo in ~/Repositories (origin, or NAME.git),
              the Claude Code chat history for the folder, its entry in
              ~/.claude.json (backed up first), and tmux or screen sessions
              named NAME. GitHub and other remotes, ~/.bashrc and the global
              hooks are never touched. mkproj lists everything first, warns
              about uncommitted work, unpushed commits and responses/ files,
              then you must type the project name to go on (Enter cancels).
              Without a terminal, pass --confirm=NAME or nothing is deleted.
              It refuses a folder with no .mkproj marker, a protected
              project, a folder with a live claude or codex session, and a
              shell that is inside the folder.

       preview [--no-global] [--agent=claude|codex|claude-desktop|codex-desktop|none] [NAME]
              Show what would be created or changed without writing anything.

       diagnose --hooks [SETTINGS_JSON]
              Run every hook command found in a Claude Code settings.json
              (default $CLAUDE_CONFIG_DIR or ~/.claude, file settings.json)
              with a hard timeout and a minimal JSON payload on stdin. Print
              a table of exit code, duration, and owner. Exit 0 if all pass,
              2 if any fail or time out. Hooks that look mutating are skipped.
              A path to an existing file works without --hooks.

       diagnose [NAME]
              Read-only diagnostics: check environment and project health
              without changing anything. Reports missing dependencies, broken
              Git guards, and venv issues with the source of each problem
              identified.

       test   Isolated end-to-end scaffold and negative tests. No global
              changes or pushes.

       version
              Print mkproj version and exit.

       help   Print this page and exit.

FILES
       .mkproj
              Per-project identity and file-tracking record. JSON. Gitignored.
              Contains installed mkproj version, install/update timestamps,
              and per-file hash pairs (template hash + installed hash + tier).

       templates/.mkproj-manifest.json
              Declares the tier for every template file. Any file not listed
              defaults to optional.

       ~/.claude/keybindings.json.last-installed-hash
              Hash sidecar for keybindings template tracking. Used only when
              --keybindings is active.

       templates/
              All files mkproj installs into new projects. Edit these to
              change what every future (and updated) project receives.

EXIT STATUS
       0      Success.
       1      Error or warnings found (--check found warnings only).
       2      --status, --scan --privacy, --audit, or --check found errors or
              projects with pending updates, unresolved conflicts, or audit
              findings.

ENVIRONMENT
       HOME          Locates ~/.claude/ for global configuration.
       TMPDIR        Scratch space for --test mode.
       STY, TMUX     When set, mkproj is already inside screen or tmux. Launching
                     into the same multiplexer is avoided: tmux switches to the
                     new session, screen runs the agent in the current one.

NAMES
       New project names are kebab-case: 1-64 ASCII characters, starting
       a-z, followed by a-z, 0-9 or hyphen (no trailing or consecutive
       hyphens, no underscore; my_tool is refused, my-tool is right).
       Python keywords are refused. Full project paths are limited to 2048
       bytes. The Python module directory under src/ is the name with
       hyphens turned into underscores (my-tool -> src/my_tool/). Names made
       before this rule keep working with every command except new setup.
       A folder prefix says what the project is: cc- (Claude Code), cx-
       (Codex), or the prefix of its template (ps- for powershell). A
       project that must keep another prefix sets "name_prefix": "cc-" in
       .mkproj, and audit and rename-prefix use it.

EXAMPLES
       # Bootstrap a new project
       cd ~/Projects && mkproj my-app

       # Bootstrap with keybindings installed
       mkproj --keybindings my_app

       # Update a single project
       cd ~/Projects/my-app && mkproj update

       # Update all projects under ~/Projects
       mkproj scan ~/Projects

       # Check for directive/infrastructure issues without writing
       mkproj check ~/Projects/my-app

       # Run safe (infrastructure-only) updates non-interactively
       mkproj update ~/Projects/my-app --safe --yes

       # Write a full issue report to the project directory
       mkproj report ~/Projects/my-app

       # Force-update a single file (use after reviewing report output)
       mkproj update ~/Projects/my-app --force-file CLAUDE.md

       # Accept your version of a file and stop flagging it
       mkproj accept ~/Projects/my-app --file .claude/rules/security.md

       # Restore deleted infrastructure files
       mkproj restore ~/Projects/my-app

       # Show all tracked files with tiers and status
       mkproj tiers ~/Projects/my-app

       # See what would change without touching anything
       mkproj status ~/Projects

       # Check environment and project health
       mkproj diagnose ~/Projects/my-app

       # Enroll an existing project
       cd ~/Projects/legacy_project && mkproj adopt

       # Non-interactive update (keep all conflicts)
       mkproj scan ~/Projects --yes --quiet

SEE ALSO
       claude(1), codex(1), git(1), screen(1)

       Project repository and documentation:
       https://github.com/BogusException/project-bootstrap
MANPAGE
}
# short_help -- what mkproj prints when it is run with no name (and the folder is not a valid project name).
short_help() {
    cat <<'TXT'
mkproj makes a new project folder with git, a Python venv, and agent files, and keeps it up to date.

Make a project (run it in the folder that will hold the new project):
  mkproj NAME                  lowercase letters, digits and hyphens, e.g. mkproj my-tool

Commands (a to z; mkproj help has the full manual):
  accept  adopt  audit  check  connect  dedupe-md  delete  diagnose  help
  migrate  pending  preview  protect  reap  rename-prefix  report  restore
  scan  status  test  tiers  unprotect  update  version

Common:
  mkproj preview NAME          show what would be created, change nothing
  mkproj audit ~/Projects      check every project against the standard
  mkproj update DIR            bring one project up to date
  mkproj delete NAME           remove a project and all its traces (asks first)
  mkproj help                  the full manual
TXT
}
cleanup_test() {
    [[ -n "$TEST_ROOT" && -d "$TEST_ROOT" && ! -L "$TEST_ROOT" &&
       "$TEST_ROOT" == "$TEST_PARENT"/mkproj-test.* ]] || return 0
    rm -rf -- "$TEST_ROOT"
}
initialize() {
    parse_args "$@"
    CONFIGURE_GLOBAL=false
    if [[ "$MODE" == help || "$MODE" == version || "$MODE" == list-templates || "$MODE" == delete ]]; then
        return 0
    fi
    if [[ "$MODE" == scan || "$MODE" == status || "$MODE" == pending || \
          "$MODE" == check || "$MODE" == safe-update || "$MODE" == report || \
          "$MODE" == restore-infra || "$MODE" == list-tiers || \
          "$MODE" == migrate || "$MODE" == reap || "$MODE" == rename-prefix || "$MODE" == dedupe-md || \
          "$MODE" == audit || "$MODE" == protect || "$MODE" == unprotect || "$MODE" == connect ]]; then
        # For single-project maintenance modes, resolve PROJECT_DIR from SCAN_DIR
        # so we can read .mkproj and set TEMPLATE_DIR. TEMPLATE_DIR must be set
        # before template_to_project_path and project_to_template_path are called,
        # or every tracked file silently drops through (G-009 root cause, defect 1).
        PROJECT_DIR="${SCAN_DIR:-$PWD}"
        local _tname
        _tname="$(jq -r '.template_name // empty' "$PROJECT_DIR/.mkproj" 2>/dev/null || true)"
        [[ -z "$_tname" ]] && _tname="$(_default_template_name)"
        TEMPLATE_NAME="$_tname"
        TEMPLATE_DIR="$TEMPLATES_DIR/$TEMPLATE_NAME"
        return 0
    fi
    if [[ "$MODE" == test ]]; then
        TEST_MODE=true
        unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
        export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
        export GIT_AUTHOR_NAME="Bootstrap test" GIT_AUTHOR_EMAIL="test@example.invalid"
        export GIT_COMMITTER_NAME="Bootstrap test" GIT_COMMITTER_EMAIL="test@example.invalid"
        TEST_PARENT="$(realpath "${TMPDIR:-/tmp}")"
        TEST_ROOT="$(mktemp -d "$TEST_PARENT/mkproj-test.XXXXXXXX")"
        export MKPROJ_CONFIG_DIR="$TEST_ROOT/config"   # connect_write must not touch the real ~/.config
        PROJECT_NAME=mkproj_test
        PROJECT_DIR="$TEST_ROOT/$PROJECT_NAME"
        BARE_REPO="$TEST_ROOT/repositories/$PROJECT_NAME.git"
        SETUP_LOCAL_REPO=true
        LAUNCH_AGENT=none
        NO_GLOBAL=true
        trap cleanup_test EXIT
    elif [[ "$HAS_PROJECT_ARG" == true ]]; then
        # accept/adopt/update modes accept a directory path, not just a project name
        if [[ "$MODE" == accept || "$MODE" == adopt || "$MODE" == update ]]; then
            if [[ -d "$PROJECT_ARG" ]]; then
                PROJECT_DIR="$(realpath -- "$PROJECT_ARG")"
                PROJECT_NAME="$(basename "$PROJECT_DIR")"
            else
                PROJECT_NAME="$PROJECT_ARG"
                PROJECT_DIR="$PWD/$PROJECT_NAME"
            fi
        else
            PROJECT_NAME="$PROJECT_ARG"
            PROJECT_DIR="$PWD/$PROJECT_NAME"
        fi
        if [[ "$MODE" == setup || "$MODE" == test ]]; then validate_name "$PROJECT_NAME"; fi
    else
        PROJECT_DIR="$PWD"
        PROJECT_NAME="$(basename "$PROJECT_DIR")"
        # No name: bootstrap in place only in a folder with a valid name that is empty or already has a
        # .git (a re-run after a failed setup resumes). Anywhere else the person most likely forgot the
        # name, so show help instead of an error.
        if [[ "$MODE" == setup ]] && { ! validate_name "$PROJECT_NAME" >/dev/null 2>&1 \
              || { [[ ! -e "$PROJECT_DIR/.git" ]] \
                   && [[ -n "$(find "$PROJECT_DIR" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]]; }; }; then
            short_help; exit 2
        fi
        if [[ "$MODE" != doctor && "$MODE" != diagnose-hooks && "$MODE" != accept ]]; then validate_name "$PROJECT_NAME"; fi
    fi
    validate_project_path "$PROJECT_DIR"
    if [[ "$MODE" == setup ]]; then validate_new_name "$PROJECT_NAME" || return 1; fi
    # Resolve template (skip for modes that don't create a project)
    if [[ "$MODE" == setup || "$MODE" == test ]]; then
        if [[ -z "$TEMPLATE_NAME" ]]; then
            # A name with a template prefix (ps-) picks that template as the default.
            local _by_name; _by_name="$(template_for_name "$PROJECT_NAME")"
            if [[ "$MODE" == setup && "${YES_MODE:-false}" == false && -t 0 ]]; then
                TEMPLATE_NAME="$(prompt_template_select "$_by_name")"
            else
                TEMPLATE_NAME="${_by_name:-$(_default_template_name)}"
            fi
        fi
        if [[ ! "$TEMPLATE_NAME" =~ ^[a-z][a-z0-9-]*$ || "$TEMPLATE_NAME" == global || ! -d "$TEMPLATES_DIR/$TEMPLATE_NAME" ]]; then
            err "Template '$TEMPLATE_NAME' not found in $TEMPLATES_DIR"; return 1
        fi
        TEMPLATE_DIR="$TEMPLATES_DIR/$TEMPLATE_NAME"
        local _prefix; _prefix="$(template_prefix "$TEMPLATE_NAME")"
        if [[ "$MODE" == setup && -n "$_prefix" && "$PROJECT_NAME" != "$_prefix"* ]]; then
            warn "Template $TEMPLATE_NAME projects use the $_prefix prefix. mkproj audit will propose $_prefix${PROJECT_NAME#c[cx]-}."
        fi
        MODULE_NAME="${PROJECT_NAME//-/_}"
        SKILL_NAME="${PROJECT_NAME#c[cx]-}"; SKILL_NAME="${SKILL_NAME//_/-}"
    fi
}

# global_is_configured -- true when the global shell and hook setup is already on this machine.
global_is_configured() {
    local bashrc="${1:-$HOME}/.bashrc"
    grep -q "auto-venv cd override" "$bashrc" 2>/dev/null \
        && grep -q "CLAUDE_PROTECTED_BRANCHES" "$bashrc" 2>/dev/null \
        && [[ -e "${1:-$HOME}/.claude/hooks/auto-import-skill.sh" ]]
}

# check_git_identity -- the first commit fails without a name and email; say so before any work.
check_git_identity() {
    if [[ -z "$(git config --get user.name 2>/dev/null)" || -z "$(git config --get user.email 2>/dev/null)" ]]; then
        warn "git user.name or user.email is not set. The first commit will fail. Run: git config --global user.name \"Your Name\"; git config --global user.email you@example.com"
    fi
}

# launch_summary -- one line for the "What will be set up" review.
launch_summary() {
    case "$LAUNCH_AGENT/${LAUNCH_CLIENT:-cli}" in
        none/*)       echo "nothing (agent: none)" ;;
        */desktop)    echo "nothing started. Open $PROJECT_DIR in ${LAUNCH_AGENT^} Desktop" ;;
        *)            echo "$LAUNCH_MODEL_LABEL in ${MUX/ask/tmux} (session title: $PROJECT_NAME)" ;;
    esac
}

# ─── Phase 1: Preflight ───────────────────────────────────────────────────────
phase1_preflight() {
    log "=== Phase 1: Preflight ==="

    # ── First: confirm the project name and path before touching anything ─────
    if [[ "$TEST_MODE" != "true" ]]; then
        echo ""
        log "  Project : $PROJECT_NAME"
        log "  Dir     : $PROJECT_DIR"
        echo ""
        local path_confirm
        read_choice path_confirm "Bootstrap '$PROJECT_NAME' in $PROJECT_DIR? [Y/n]: " y yYnN
        if [[ "${path_confirm,,}" == "n" ]]; then
            err "Aborted."
            exit 1
        fi
        echo ""
    fi

    check_prerequisites
    if [[ "$TEST_MODE" != true && ( -n "${GIT_DIR:-}" || -n "${GIT_WORK_TREE:-}" || -n "${GIT_INDEX_FILE:-}" ) ]]; then
        err "Unset Git path override variables before bootstrapping."; return 1
    fi
    check_project_repo
    if [[ "$TEST_MODE" == true ]]; then
        check_repo_destination
        return 0
    fi

    # Ask about bare repo next, so the summary can reflect the choice
    local local_repo_ans
    read_choice local_repo_ans "Set up a local bare repo in ~/Repositories/$PROJECT_NAME.git? [Y/n]: " y yYnN
    if [[ "${local_repo_ans,,}" != "n" ]]; then
        SETUP_LOCAL_REPO=true
        BARE_REPO="$(realpath -m -- "${MKPROJ_REPOSITORIES_DIR:-$HOME/Repositories}/$PROJECT_NAME.git")"
    fi

    check_repo_destination
    if [[ "$LAUNCH_AGENT" == ask ]]; then
        if _interactive; then prompt_launch_agent || return 1
        else err "Agent is not set. Pass --agent=claude|codex|claude-desktop|codex-desktop|none."; return 1; fi
    fi
    if agent_launches; then
        command -v "$LAUNCH_AGENT" >/dev/null || { err "Selected agent is not installed: $LAUNCH_AGENT. Install it, or pick a Desktop choice."; return 1; }
    fi
    check_git_identity
    if [[ "$LAUNCH_AGENT" == claude ]] && agent_launches; then prompt_claude_options || return 1
    elif agent_launches; then LAUNCH_CMD=("$LAUNCH_AGENT"); LAUNCH_MODEL_LABEL="$LAUNCH_AGENT"; fi
    if [[ "$NO_GLOBAL" == false ]]; then
        if global_is_configured; then
            log "Global shell/hooks: already set up on this machine, nothing to ask."
        elif _interactive; then
            cat <<'TXT'

Global setup changes files OUTSIDE this project, once per machine:
  - ~/.bashrc: auto-activates a project's .venv when you cd into it,
    and sets CLAUDE_PROTECTED_BRANCHES.
  - ~/.claude/hooks: adds one hook that checks imported skills.
Each file is backed up first. Re-running changes nothing.
Answer Y on the first run on a new machine. N skips it; run mkproj again later to add it.
TXT
            local global_choice
            read_choice global_choice "Configure global shell/hooks? [Y/n]: " y yYnN || return 1
            [[ "$global_choice" == n ]] || CONFIGURE_GLOBAL=true
        fi
    fi
    prompt_mux || return 1

    # Summary of what will be created
    echo ""
    log "What will be set up:"
    log "  Project : $PROJECT_NAME"
    log "  Dir     : $PROJECT_DIR"
    log "  Git     : branch main"
    if [[ "$SETUP_LOCAL_REPO" == "true" ]]; then
        log "  Remote  : ~/Repositories/$PROJECT_NAME.git  (bare repo)"
    else
        log "  Remote  : none  (add later — docs/adding-remotes.md)"
    fi
    log "  Template: $TEMPLATE_NAME"
    log "  Python  : .venv + requirements.txt stub"
    log "  Agent   : ${LAUNCH_AGENT}${LAUNCH_CLIENT:+ ($LAUNCH_CLIENT)}"
    local scripts dirs=""
    scripts="$(cd "$TEMPLATE_DIR/project" && printf '%s  ' *.sh)"
    case "$LAUNCH_AGENT" in
        claude) log "  Files   : CLAUDE.md  README.md  .gitignore  .env.example  ${scripts}(no AGENTS.md)" ;;
        codex)  log "  Files   : AGENTS.md  README.md  .gitignore  .env.example  ${scripts}(no CLAUDE.md, no .claude/)" ;;
        *)      log "  Files   : CLAUDE.md  AGENTS.md  README.md  .gitignore  .env.example  ${scripts%  }" ;;
    esac
    if [[ "$LAUNCH_AGENT" != codex ]]; then
        log "  Claude  : settings.json + $(find "$TEMPLATE_DIR/claude/hooks" -name '*.sh' 2>/dev/null | wc -l | tr -d ' ') hooks + $(find "$TEMPLATE_DIR/claude/rules" -name '*.md' 2>/dev/null | wc -l | tr -d ' ') rules (from templates/$TEMPLATE_NAME)"
    fi
    [[ -d "$TEMPLATE_DIR/project/src" ]] && dirs="src/${PROJECT_NAME//-/_}/  "
    [[ -d "$TEMPLATE_DIR/project/skill" ]] && dirs="skill/  "
    log "  Dirs    : ${dirs}tests/  docs/  tasks/  responses/"
    log "  Global  : $CONFIGURE_GLOBAL (verified configuration backups before edits)"
    log "  Launch  : $(launch_summary)"
    echo ""

    local confirm
    read_choice confirm "Proceed? [Y/n]: " y yYnN
    [[ "${confirm,,}" == "n" ]] && { err "Aborted."; exit 1; }
    echo ""
}

# ─── Phase 2: Git ─────────────────────────────────────────────────────────────
phase2_git() {
    log "=== Phase 2: Git ==="

    if [[ ! -d "$PROJECT_DIR/.git" ]]; then
        git -C "$PROJECT_DIR" init -q
        git -C "$PROJECT_DIR" checkout -qb main
        log "  Initialised repo on branch main"
    else
        log "  .git exists — skipping init"
    fi

    if [[ "$SETUP_LOCAL_REPO" == "true" ]]; then
        mkdir -p -- "$(dirname "$BARE_REPO")"
        if [[ ! -e "$BARE_REPO" ]]; then
            git init --bare -q "$BARE_REPO"
            log "  Created bare repo: $BARE_REPO"
        fi
        if ! git -C "$PROJECT_DIR" remote get-url origin >/dev/null 2>&1; then
            backup_config "$(git -C "$PROJECT_DIR" rev-parse --absolute-git-dir)/config"
            git -C "$PROJECT_DIR" remote add origin "$BARE_REPO"
        fi
        log "  Remote origin → $BARE_REPO"
    else
        log "  No remote configured — add one later (see docs/adding-remotes.md)"
    fi
}

# ─── Phase 3: Python ──────────────────────────────────────────────────────────
phase3_python() {
    log "=== Phase 3: Python ==="

    if [[ ! -d "$PROJECT_DIR/.venv" ]]; then
        python3 -m venv "$PROJECT_DIR/.venv"
        log "  Created .venv"
    else
        log "  .venv exists — skipping"
    fi

    if [[ ! -f "$PROJECT_DIR/requirements.txt" ]]; then
        cp "$TEMPLATE_DIR/project/requirements.txt" "$PROJECT_DIR/requirements.txt"
        CREATED_FILES+=(requirements.txt)
        log "  Created requirements.txt"
    else
        log "  requirements.txt exists — skipping"
    fi
}

# ─── Template helpers ─────────────────────────────────────────────────────────
_default_template_name() {
    local f="$TEMPLATES_DIR/.default"
    [[ -f "$f" ]] && tr -d '[:space:]' < "$f" || echo "claude-code"
}

list_templates() {
    local def; def="$(_default_template_name)"
    if [[ -d "$TEMPLATES_DIR/$def" ]]; then echo "$def"; fi
    while IFS= read -r -d '' d; do
        local n; n="$(basename "$d")"
        if [[ "$n" != "$def" ]]; then echo "$n"; fi
    done < <(find "$TEMPLATES_DIR" -mindepth 1 -maxdepth 1 -type d \
                ! -name 'global' -print0 | sort -z)
}

# template_default_agent TEMPLATE -- claude|codex, from templates/TEMPLATE/.agent (claude when absent).
template_default_agent() {
    local f="$TEMPLATES_DIR/$1/.agent" a=""
    [[ "$1" =~ ^[a-z][a-z0-9-]*$ && -f "$f" ]] && a="$(tr -d '[:space:]' < "$f")"
    case "$a" in codex) echo codex ;; *) echo claude ;; esac
}

# prompt_launch_agent -- sets LAUNCH_AGENT (claude|codex|none) and LAUNCH_CLIENT (cli|desktop).
# Enter picks the template's default agent (Claude Code, or Codex for the codex template).
prompt_launch_agent() {
    local def=1 ch tag_c="" tag_x=""
    [[ "$(template_default_agent "$TEMPLATE_NAME")" == codex ]] && def=2
    command -v claude >/dev/null 2>&1 || tag_c=" (not installed)"
    command -v codex  >/dev/null 2>&1 || tag_x=" (not installed)"
    printf '\nAgent for %s (%s template):\n' "$PROJECT_NAME" "$TEMPLATE_NAME" >&2
    printf '  1) Claude Code%s\n  2) Codex%s\n  3) Claude Desktop (opens the folder, starts nothing)\n  4) Codex Desktop (opens the folder, starts nothing)\n  5) None (all files, starts nothing)\n' "$tag_c" "$tag_x" >&2
    read_choice ch "Choose agent [$def]: " "$def" 12345 || return
    case "$ch" in
        1) LAUNCH_AGENT=claude; LAUNCH_CLIENT=cli ;;
        2) LAUNCH_AGENT=codex;  LAUNCH_CLIENT=cli ;;
        3) LAUNCH_AGENT=claude; LAUNCH_CLIENT=desktop ;;
        4) LAUNCH_AGENT=codex;  LAUNCH_CLIENT=desktop ;;
        5) LAUNCH_AGENT=none;   LAUNCH_CLIENT=cli ;;
    esac
}

# _interactive -- true when mkproj may ask questions.
_interactive() { [[ "${YES_MODE:-false}" == false && -t 0 ]]; }

# agent_launches -- true when the chosen agent starts in a terminal at the end.
agent_launches() { [[ "$LAUNCH_AGENT" != none && "${LAUNCH_CLIENT:-cli}" == cli ]]; }

# prompt_claude_options -- sets LAUNCH_CMD (array), LAUNCH_MODEL_LABEL. Defaults: opusplan, medium.
# Without a terminal (or with --yes) the defaults are used and nothing is asked.
prompt_claude_options() {
    local bypass=true model_val=opusplan effort_val=medium ch
    LAUNCH_CMD=(claude); LAUNCH_MODEL_LABEL=claude
    if _interactive; then
        echo ""
        log "Configure Claude Code launch:"
        read_choice ch "  Bypass permission prompts? [Y/n]: " y yYnN || return
        [[ "${ch,,}" != n ]] || bypass=false
        echo ""
        log "  Model:"
        log "    1) haiku        - fast, lightweight tasks"
        log "    2) sonnet       - standard daily coding"
        log "    3) sonnet[1m]   - sonnet with 1M context window"
        log "    4) opus         - complex architectural tasks"
        log "    5) opusplan     - opus for planning, sonnet for execution  [default]"
        log "    6) fable        - deep reasoning, long autonomous sessions"
        log "    7) fable[1m]    - fable with 1M context window"
        log "    8) best         - latest fable or opus (plan-dependent)"
        read_choice ch "  Choose model [1-8, default 5]: " 5 12345678 || return
        case "$ch" in
            1) model_val=haiku ;; 2) model_val=sonnet ;; 3) model_val="sonnet[1m]" ;; 4) model_val=opus ;;
            5) model_val=opusplan ;; 6) model_val=fable ;; 7) model_val="fable[1m]" ;; 8) model_val=best ;;
        esac
        echo ""
        log "  Effort:  1) low  2) medium [default]  3) high  4) max"
        read_choice ch "  Choose effort [1-4, default 2]: " 2 1234 || return
        case "$ch" in 1) effort_val=low ;; 2) effort_val=medium ;; 3) effort_val=high ;; 4) effort_val=max ;; esac
    fi
    [[ "$bypass" == false ]] || LAUNCH_CMD+=(--dangerously-skip-permissions)
    LAUNCH_CMD+=(--model "$model_val" --effort "$effort_val")
    LAUNCH_MODEL_LABEL="$model_val/$effort_val"
}

# unique_session_name NAME -- NAME, or NAME-2, NAME-3 ... when a tmux or screen session already has it.
unique_session_name() {
    local base="$1" n=1 name="$1"
    while { command -v tmux >/dev/null 2>&1 && tmux has-session -t "=$name" 2>/dev/null; } \
        || { command -v screen >/dev/null 2>&1 && screen -ls 2>/dev/null | grep -qE "[0-9]+\.${name}[[:space:]]"; }; do
        n=$((n+1)); name="$base-$n"
        (( n < 99 )) || break
    done
    printf '%s\n' "$name"
}

# default_mux -- tmux when installed, else screen, else bash.
default_mux() {
    if command -v tmux >/dev/null 2>&1; then echo tmux
    elif command -v screen >/dev/null 2>&1; then echo screen
    else echo bash
    fi
}

# prompt_mux -- sets MUX (tmux|screen|bash) unless --mux gave it. Enter picks tmux.
# The launch line names the model, so it must come after prompt_claude_options.
prompt_mux() {
    agent_launches || return 0
    [[ "${MUX:-ask}" == ask ]] || return 0
    local what="$LAUNCH_AGENT"
    [[ "$LAUNCH_AGENT" == claude ]] && what="$LAUNCH_MODEL_LABEL"
    if ! _interactive; then MUX="$(default_mux)"; return 0; fi
    local ch
    printf '\nWhere to run it (session title: %s):\n  1) launch %s in tmux%s\n  2) launch %s in screen%s\n  3) launch %s in bash (this terminal)\n' \
        "$PROJECT_NAME" "$what" "$(command -v tmux >/dev/null 2>&1 || echo ' (not installed)')" \
        "$what" "$(command -v screen >/dev/null 2>&1 || echo ' (not installed)')" "$what" >&2
    read_choice ch "Choose [1]: " 1 123 || return
    case "$ch" in 1) MUX=tmux ;; 2) MUX=screen ;; 3) MUX=bash ;; esac
}

# prompt_template_select [DEFAULT]  DEFAULT: the template to offer first (from the name prefix).
prompt_template_select() {
    local def="${1:-}"
    [[ -n "$def" ]] || def="$(_default_template_name)"
    local templates=()
    readarray -t templates < <(list_templates)
    if (( ${#templates[@]} == 1 )); then
        echo "${templates[0]}"; return
    fi
    printf '\nAvailable templates:\n' >&2
    local i
    for (( i=0; i<${#templates[@]}; i++ )); do
        printf '  %d) %s\n' "$((i+1))" "${templates[$i]}" >&2
    done
    local def_idx=1
    for (( i=0; i<${#templates[@]}; i++ )); do
        [[ "${templates[$i]}" == "$def" ]] && def_idx=$((i+1)) && break
    done
    local choice
    while true; do
        printf '\nSelect template [%d - %s]: ' "$def_idx" "${templates[$((def_idx-1))]}" >&2
        IFS= read -r choice
        choice="${choice:-$def_idx}"
        if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#templates[@]} )); then
            echo "${templates[$((choice-1))]}"; return
        fi
        printf 'Invalid. Enter 1-%d.\n' "${#templates[@]}" >&2
    done
}

install_project_tree() {
    local tree="$TEMPLATE_DIR/project"
    [[ -d "$tree" ]] || { err "Template project tree not found: $tree"; return 1; }
    while IFS= read -r -d '' src; do
        local rel="${src#$tree/}"
        local rel_dst="${rel//\{\{PROJECT_NAME\}\}/$PROJECT_NAME}"
        rel_dst="${rel_dst//\{\{MODULE_NAME\}\}/$MODULE_NAME}"
        rel_dst="${rel_dst//\{\{SKILL_NAME\}\}/$SKILL_NAME}"
        if [[ "$(basename "$src")" == ".gitkeep" ]]; then
            mkdir -p "$PROJECT_DIR/$(dirname "$rel_dst")"
            continue
        fi
        agent_allows "$rel_dst" "$(install_agent)" || continue
        local dst="$PROJECT_DIR/$rel_dst"
        if [[ -f "$dst" ]]; then log "  exists — $rel_dst"; continue; fi
        mkdir -p "$(dirname "$dst")"
        sed -e "s/{{PROJECT_NAME}}/$PROJECT_NAME/g" \
            -e "s/{{MODULE_NAME}}/$MODULE_NAME/g" \
            -e "s/{{SKILL_NAME}}/$SKILL_NAME/g" \
            "$src" > "$dst"
        [[ "$src" == *.sh ]] && chmod +x "$dst"
        CREATED_FILES+=("$rel_dst")
        log "  created — $rel_dst"
    done < <(find "$tree" -type f -print0 | sort -z)
}

install_claude_tree() {
    local tree="$TEMPLATE_DIR/claude"
    [[ -d "$tree" ]] || { err "Template claude tree not found: $tree"; return 1; }
    mkdir -p "$PROJECT_DIR/.claude"
    if [[ "$(install_agent)" == codex ]]; then
        log "  agent=codex: Claude hooks, rules and skills not installed"
        return 0
    fi
    while IFS= read -r -d '' src; do
        local rel="${src#$tree/}"
        if [[ "$(basename "$src")" == ".gitkeep" ]]; then
            mkdir -p "$PROJECT_DIR/.claude/$(dirname "$rel")"
            continue
        fi
        local dst="$PROJECT_DIR/.claude/$rel"
        if [[ -f "$dst" ]]; then log "  exists — .claude/$rel"; continue; fi
        mkdir -p "$(dirname "$dst")"
        cp "$src" "$dst"
        [[ "$src" == *.sh ]] && chmod +x "$dst"
        CREATED_FILES+=(".claude/$rel")
        log "  installed — .claude/$rel"
    done < <(find "$tree" -type f -print0 | sort -z)
}

install_git_hooks() {
    local tree="$TEMPLATE_DIR/git-hooks"
    [[ -d "$tree" ]] || return 0
    while IFS= read -r -d '' src; do
        local name; name="$(basename "$src")"
        [[ "$name" == ".gitkeep" ]] && continue
        local dst="$PROJECT_DIR/.git/hooks/$name"
        if [[ -f "$dst" ]]; then log "  exists — .git/hooks/$name"; continue; fi
        cp "$src" "$dst"
        chmod +x "$dst"
        CREATED_FILES+=(".git/hooks/$name")
        log "  git-hook: $name"
    done < <(find "$tree" -maxdepth 1 -type f -print0 | sort -z)
}

# ─── Phase 4: Root files ──────────────────────────────────────────────────────
phase4_root_files() {
    log "=== Phase 4: Root files ==="
    # Handled by install_project_tree() in phase 6
    :
}

# ─── Phase 5: Claude Code config ──────────────────────────────────────────────
phase5_claude_config() {
    log "=== Phase 5: Claude Code config ==="

    install_claude_tree

    # Claude-only config is skipped for a codex project (see lib/agent.sh)
    if [[ "$(install_agent)" == codex ]]; then
        log "  agent=codex: settings.json and protected-branches not generated"
        return 0
    fi

    # Disable branch protection by default (single-developer workflow)
    if [[ ! -f "$PROJECT_DIR/.claude/protected-branches" ]]; then
        touch "$PROJECT_DIR/.claude/protected-branches"
        CREATED_FILES+=(.claude/protected-branches)
        log "  created .claude/protected-branches (branch protection disabled)"
    fi

    # settings.json is generated dynamically (not a template file)
    if [[ ! -f "$PROJECT_DIR/.claude/settings.json" ]]; then
        generate_settings_json > "$PROJECT_DIR/.claude/settings.json"
        CREATED_FILES+=(.claude/settings.json)
        log "  generated settings.json"
    else
        log "  settings.json exists — skipping"
    fi
}

generate_settings_json() {
    local t_guard t_auto_test t_format t_session t_notify t_save t_commit
    t_guard="$(cfg_get HOOK_TIMEOUT_GUARD)"
    t_auto_test="$(cfg_get HOOK_TIMEOUT_AUTO_TEST)"
    t_format="$(cfg_get HOOK_TIMEOUT_FORMAT)"
    t_session="$(cfg_get HOOK_TIMEOUT_SESSION_START)"
    t_notify="$(cfg_get HOOK_TIMEOUT_NOTIFY)"
    t_save="$(cfg_get HOOK_TIMEOUT_SAVE_RESPONSE)"
    t_commit="$(cfg_get HOOK_TIMEOUT_AUTO_COMMIT)"
    # Quoted heredoc keeps $CLAUDE_PROJECT_DIR literal; placeholders are
    # replaced with validated integers from the user config (default = old values).
    cat <<'EOF' | sed -e "s/@@GUARD@@/$t_guard/g" -e "s/@@AUTO_TEST@@/$t_auto_test/g" \
        -e "s/@@FORMAT@@/$t_format/g" -e "s/@@SESSION_START@@/$t_session/g" \
        -e "s/@@NOTIFY@@/$t_notify/g" -e "s/@@SAVE_RESPONSE@@/$t_save/g" \
        -e "s/@@AUTO_COMMIT@@/$t_commit/g"
{
  "$schema": "https://json.schemastore.org/claude-code-settings.json",
  "permissions": {
    "allow": [
      "Bash(git add *)",
      "Bash(git commit *)",
      "Bash(git push *)",
      "Bash(git push)",
      "Bash(git status)",
      "Bash(git diff *)",
      "Bash(git log *)",
      "Bash(git branch *)",
      "Bash(git stash *)",
      "Bash(git fetch *)",
      "Bash(git checkout *)",
      "Bash(git switch *)",
      "Bash(git remote *)",
      "Bash(git init *)",
      "Bash(git mv *)",
      "Bash(chmod +x *)",
      "Bash(python3 *)",
      "Bash(python *)",
      "Bash(find *)",
      "Bash(grep *)",
      "Bash(ls *)",
      "Bash(mkdir *)",
      "Bash(touch *)",
      "Bash(.claude/hooks/*.sh)"
    ],
    "deny": [
      "Read(**/.env)",
      "Read(**/.env.*)",
      "Read(**/secrets/**)",
      "Read(**/*.pem)",
      "Read(**/*.key)",
      "Edit(**/.env)",
      "Edit(**/.env.*)",
      "Edit(**/secrets/**)",
      "Edit(**/*.pem)",
      "Edit(**/*.key)"
    ]
  },
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Edit|Write",
        "hooks": [
          {"type": "command", "command": "$CLAUDE_PROJECT_DIR/.claude/hooks/protect-files.sh",        "timeout": @@GUARD@@, "statusMessage": "Checking file protections..."},
          {"type": "command", "command": "$CLAUDE_PROJECT_DIR/.claude/hooks/warn-large-files.sh",     "timeout": @@GUARD@@, "statusMessage": "Checking for build artifacts..."},
          {"type": "command", "command": "$CLAUDE_PROJECT_DIR/.claude/hooks/scan-secrets.sh",         "timeout": @@GUARD@@, "statusMessage": "Scanning for secrets..."}
        ]
      },
      {
        "matcher": "Bash",
        "hooks": [
          {"type": "command", "command": "$CLAUDE_PROJECT_DIR/.claude/hooks/block-dangerous-commands.sh", "timeout": @@GUARD@@, "statusMessage": "Checking command safety..."}
        ]
      }
    ],
    "PostToolUse": [
      {
        "matcher": "Edit|Write",
        "hooks": [
          {"type": "command", "command": "$CLAUDE_PROJECT_DIR/.claude/hooks/auto-test.sh",            "timeout": @@AUTO_TEST@@, "statusMessage": "Running tests..."},
          {"type": "command", "command": "$CLAUDE_PROJECT_DIR/.claude/hooks/format-on-save.sh",       "timeout": @@FORMAT@@, "statusMessage": "Formatting..."}
        ]
      }
    ],
    "SessionStart": [
      {
        "matcher": "",
        "hooks": [
          {"type": "command", "command": "$CLAUDE_PROJECT_DIR/.claude/hooks/session-start.sh",        "timeout": @@SESSION_START@@, "statusMessage": "Loading project context..."}
        ]
      }
    ],
    "Notification": [
      {
        "matcher": "",
        "hooks": [
          {"type": "command", "command": "$CLAUDE_PROJECT_DIR/.claude/hooks/notify.sh",               "timeout": @@NOTIFY@@}
        ]
      }
    ],
    "Stop": [
      {
        "matcher": "",
        "hooks": [
          {"type": "command", "command": "$CLAUDE_PROJECT_DIR/.claude/hooks/save-response.sh",        "timeout": @@SAVE_RESPONSE@@, "statusMessage": "Saving response..."},
          {"type": "command", "command": "$CLAUDE_PROJECT_DIR/.claude/hooks/auto-commit.sh",          "timeout": @@AUTO_COMMIT@@, "statusMessage": "Auto-committing changes..."}
        ]
      }
    ]
  }
}
EOF
}

# ─── Phase 6: Project structure ───────────────────────────────────────────────
phase6_structure() {
    log "=== Phase 6: Project structure ==="

    install_project_tree
    # A .gitignore that was already in the folder is kept, so add what it lacks.
    ignore_ensure "$PROJECT_DIR"

    # src/<module>/ requires dynamic MODULE_NAME; create Python package after walker.
    # A template without project/src/ (skill) gets no package.
    if [[ ! -d "$TEMPLATE_DIR/project/src" ]]; then
        :
    elif [[ ! -d "$PROJECT_DIR/src/$MODULE_NAME" ]]; then
        mkdir -p "$PROJECT_DIR/src/$MODULE_NAME"
        touch "$PROJECT_DIR/src/$MODULE_NAME/__init__.py"
        CREATED_FILES+=("src/$MODULE_NAME/__init__.py")
        log "  created src/$MODULE_NAME/"
    else
        log "  src/$MODULE_NAME/ exists — skipping"
    fi

    # connect.ps1 and connect.sh name the host, so they are git-ignored and not in CREATED_FILES.
    if [[ "${LAUNCH_CLIENT:-cli}" == cli ]]; then
        connect_write "$PROJECT_DIR" "$(install_agent)" || warn "connect scripts were not written. Run: mkproj connect $PROJECT_DIR"
    else
        log "  connect scripts skipped (desktop app: open the folder directly)"
    fi

    # Made here, not from a template .gitkeep: responses/ is git-ignored, so a built template's
    # .gitkeep never reaches a clone, and the project would have no responses/.
    mkdir -p "$PROJECT_DIR/responses/internal"
    log "  responses/ ready (private, git-ignored)"
}

# ─── Phase 7: Global setup (idempotent) ───────────────────────────────────────
phase7_global() {
    if [[ "$TEST_MODE" == true || "$CONFIGURE_GLOBAL" != true ]]; then
        log "Global setup skipped."
        return 0
    fi
    local global_root="${1:-$HOME}"
    local global_hook="$global_root/.claude/hooks/auto-import-skill.sh"
    local settings="$global_root/.claude/settings.json" bashrc="$global_root/.bashrc" content
    if [[ -f "$settings" ]]; then
        jq empty "$settings"
        if ! jq -e '.hooks.PostToolUse[]? | select(.matcher == "Skill") | .hooks[]? | select(.command | contains("auto-import-skill"))' "$settings" >/dev/null; then
            local skill_timeout
            skill_timeout="$(cfg_get HOOK_TIMEOUT_GLOBAL_SKILL_IMPORT)"
            content="$(jq --argjson t "$skill_timeout" '.hooks.PostToolUse += [{"matcher":"Skill","hooks":[{"type":"command","command":"~/.claude/hooks/auto-import-skill.sh","timeout":$t,"statusMessage":"Checking skill locality..."}]}]' "$settings")"
            replace_config "$settings" "$content"$'\n'
        fi
    fi
    if [[ ! -e "$global_hook" ]]; then
        mkdir -p -- "$(dirname "$global_hook")"
        cp "$TEMPLATE_DIR/claude/hooks/auto-import-skill.sh" "$global_hook"
        chmod u+x "$global_hook"
    fi
    content=""
    [[ ! -f "$bashrc" ]] || content="$(cat "$bashrc")"
    local changed=false
    if ! grep -q "CLAUDE_PROTECTED_BRANCHES" "$bashrc" 2>/dev/null; then
        content+=$'\nexport CLAUDE_PROTECTED_BRANCHES=""\n'
        changed=true
    fi
    local auto_venv legacy_venv
    auto_venv="$(cat <<'BASHRC'
# auto-venv cd override
cd() {
    builtin cd "$@" || return
    if [[ -n "${MKPROJ_AUTO_VENV:-}" && "${VIRTUAL_ENV:-}" == "$MKPROJ_AUTO_VENV" ]]; then
        deactivate
        unset MKPROJ_AUTO_VENV
    fi
    if [[ -f .venv/bin/activate && -z "${VIRTUAL_ENV:-}" ]]; then
        source .venv/bin/activate || return
        MKPROJ_AUTO_VENV="$VIRTUAL_ENV"
    fi
}
BASHRC
)"
    legacy_venv="$(cat <<'BASHRC'
# auto-venv cd override
cd() {
    builtin cd "$@"
    if [[ -f ".venv/bin/activate" && -z "${VIRTUAL_ENV:-}" ]]; then
        source .venv/bin/activate
    fi
}
BASHRC
)"
    if [[ "$content" == *"$legacy_venv"* ]]; then
        content="${content/"$legacy_venv"/"$auto_venv"}"
        changed=true
    elif ! grep -q "auto-venv cd override" "$bashrc" 2>/dev/null; then
        content+=$'\n'"$auto_venv"
        changed=true
    elif [[ "$content" != *MKPROJ_AUTO_VENV* ]]; then
        warn "Custom auto-venv function retained; review its environment switching manually."
    fi
    if [[ "$changed" == true ]]; then replace_config "$bashrc" "$content"$'\n'; fi

    if [[ "$INSTALL_KEYBINDINGS" == true ]]; then
        local kb_src="$TEMPLATES_DIR/global/keybindings.json"
        local kb_dst="$global_root/.claude/keybindings.json"
        local kb_hash_file="$global_root/.claude/keybindings.json.last-installed-hash"
        local template_hash
        template_hash="$(sha256sum "$kb_src" | cut -d' ' -f1)"
        if [[ ! -e "$kb_dst" ]]; then
            mkdir -p -- "$(dirname "$kb_dst")"
            cp -- "$kb_src" "$kb_dst"
            printf '%s\n' "$template_hash" > "$kb_hash_file"
            log "  keybindings: installed"
        else
            local installed_hash=""
            [[ -f "$kb_hash_file" ]] && installed_hash="$(< "$kb_hash_file")"
            if [[ -z "$installed_hash" ]]; then
                printf '%s\n' "$template_hash" > "$kb_hash_file"
                log "  keybindings: present (no install record; recorded current template hash)"
            elif [[ "$template_hash" != "$installed_hash" ]]; then
                backup_config "$kb_dst" || return
                cp -- "$kb_src" "$kb_dst"
                printf '%s\n' "$template_hash" > "$kb_hash_file"
                log "  keybindings: updated (template changed)"
            else
                log "  keybindings: up to date"
            fi
        fi
    fi
}

write_registry_initial() {
    local components='["core","venv","docs","tasks","hooks","rules","settings"]'
    registry_create "$PROJECT_DIR" "$MKPROJ_VERSION" "$components" "$(install_agent)" "$TEMPLATE_NAME"
    local tpl_file rel tpl_hash disk_hash tier
    while IFS= read -r -d '' tpl_file; do
        rel="$(template_to_project_path "$tpl_file")"
        [[ -n "$rel" ]] || continue
        [[ -f "$PROJECT_DIR/$rel" ]] || continue
        tpl_hash="$(sha256sum "$tpl_file" | cut -d' ' -f1)"
        disk_hash="$(sha256sum "$PROJECT_DIR/$rel" | cut -d' ' -f1)"
        tier="$(file_tier "$rel")"
        registry_set_file "$PROJECT_DIR" "$rel" "$tpl_hash" "$disk_hash" "installed" "$tier"
    done < <(find "$TEMPLATE_DIR/project" "$TEMPLATE_DIR/claude" -type f \( \
        ! -name ".gitkeep" \
        \) -print0)
    if [[ -f "$PROJECT_DIR/.claude/settings.json" ]]; then
        local gen_hash
        gen_hash="$(generate_settings_json | sha256sum | cut -d' ' -f1)"
        disk_hash="$(sha256sum "$PROJECT_DIR/.claude/settings.json" | cut -d' ' -f1)"
        tier="$(file_tier ".claude/settings.json")"
        registry_set_file "$PROJECT_DIR" ".claude/settings.json" "$gen_hash" "$disk_hash" "installed" "$tier"
    fi
    log "  wrote .mkproj"
}

# ─── Phase 8: Initial commit ──────────────────────────────────────────────────
phase8_commit() {
    local message="Initial project scaffold"
    git -C "$PROJECT_DIR" diff --cached --quiet || {
        err "Index contains staged user changes; nothing was automatically added."; return 1;
    }
    if (( ${#CREATED_FILES[@]} )); then
        git -C "$PROJECT_DIR" add -- "${CREATED_FILES[@]}"
        if ! git -C "$PROJECT_DIR" diff --cached --quiet; then
            if git -C "$PROJECT_DIR" rev-parse HEAD >/dev/null 2>&1; then message="Complete project scaffold"; fi
            git -C "$PROJECT_DIR" commit -m "$message"
        fi
    fi
    write_registry_initial
    if [[ "$TEST_MODE" == true ]]; then
        log "Test mode: remote push skipped."
    elif git -C "$PROJECT_DIR" remote get-url origin >/dev/null 2>&1; then
        git -C "$PROJECT_DIR" push -u origin main
    fi
}

# ─── Phase 9: Verify ──────────────────────────────────────────────────────────
phase9_verify() {
    log "=== Phase 9: Verify ==="

    local file
    local agent; agent="$(install_agent)"
    for file in CLAUDE.md AGENTS.md .gitignore .gitattributes .claude/settings.json; do
        agent_allows "$file" "$agent" || continue
        [[ -f "$PROJECT_DIR/$file" ]] || { err "Required file missing: $file"; return 1; }
    done
    if agent_allows .claude/settings.json "$agent"; then
        jq empty "$PROJECT_DIR/.claude/settings.json"
    fi
    verify_privacy_rules
    [[ -x "$PROJECT_DIR/.venv/bin/python" ]] || { err "Project venv is not executable."; return 1; }
    "$PROJECT_DIR/.venv/bin/python" -c 'import pathlib,sys; sys.exit(pathlib.Path(sys.prefix).resolve()!=pathlib.Path(sys.argv[1]).resolve())' "$PROJECT_DIR/.venv"
    if [[ "$TEST_MODE" != true ]]; then
        PIP_DISABLE_PIP_VERSION_CHECK=1 "$PROJECT_DIR/.venv/bin/python" -m pip install -r "$PROJECT_DIR/requirements.txt" -q
    fi
    if [[ ! -e "$PROJECT_DIR/.env" ]]; then cp "$PROJECT_DIR/.env.example" "$PROJECT_DIR/.env"; fi
    log "Project verified."
}

launch_agent() {
    if [[ "$LAUNCH_AGENT" == none || "$TEST_MODE" == true ]]; then return 0; fi
    if [[ "${LAUNCH_CLIENT:-cli}" == desktop ]]; then print_desktop_handoff; return 0; fi
    if [[ -z "${LAUNCH_CMD[*]:-}" ]]; then LAUNCH_CMD=("$LAUNCH_AGENT"); fi
    cd -- "$PROJECT_DIR"
    echo ""
    log "Launching: ${LAUNCH_CMD[*]}"
    echo ""
    run_in_mux "${LAUNCH_CMD[@]}"
}

# print_desktop_handoff -- a desktop app is not started. Show the folder to open as the working folder.
print_desktop_handoff() {
    local app="${LAUNCH_AGENT^} Desktop" clip=""
    echo ""
    log "Open this folder as the working folder in $app:"
    printf '\n    %s\n\n' "$PROJECT_DIR"
    if command -v wl-copy >/dev/null 2>&1; then clip=wl-copy
    elif command -v xclip >/dev/null 2>&1; then clip="xclip -selection clipboard"
    elif command -v clip.exe >/dev/null 2>&1; then clip=clip.exe; fi
    if [[ -n "$clip" && -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]] && printf '%s' "$PROJECT_DIR" | $clip 2>/dev/null; then
        log "The path is on your clipboard."
    fi
    if [[ -n "${SSH_CONNECTION:-}" ]]; then
        warn "You are connected over SSH. A desktop app runs on your own computer and cannot open this folder from here. Mount it (sshfs) or clone it: git clone $(hostname):$PROJECT_DIR"
    fi
}

# run_in_mux CMD... -- run CMD in the project folder inside tmux, screen, or this shell (MUX).
# The session title is the project name (or NAME-2 when that title is taken). When the command
# ends, an interactive shell stays open in the project folder.
run_in_mux() {
    local mux="${MUX:-ask}" name inner
    [[ "$mux" != ask ]] || mux="$(default_mux)"
    if [[ "$mux" != bash && ! -t 0 ]]; then
        warn "No terminal for $mux; running in bash."; mux=bash
    fi
    if [[ "$mux" == tmux ]] && ! command -v tmux >/dev/null 2>&1; then warn "tmux is not installed; running in bash."; mux=bash; fi
    if [[ "$mux" == screen ]] && ! command -v screen >/dev/null 2>&1; then warn "screen is not installed; running in bash."; mux=bash; fi
    if [[ "$mux" == screen && -n "${STY:-}" ]]; then warn "Already inside screen; running in this session."; mux=bash; fi
    name="$(unique_session_name "$PROJECT_NAME")"
    [[ "$name" == "$PROJECT_NAME" ]] || warn "A session named $PROJECT_NAME exists; this one is $name."
    printf -v inner '%q ' "$@"
    inner+="; exec bash"
    case "$mux" in
        tmux)
            if [[ -n "${TMUX:-}" ]]; then
                tmux new-session -d -s "$name" -c "$PROJECT_DIR" "$inner"
                log "Started tmux session $name. Switching to it."
                exec tmux switch-client -t "=$name"
            fi
            exec tmux new-session -s "$name" -c "$PROJECT_DIR" "$inner" ;;
        screen) exec screen -S "$name" bash -c "$inner" ;;
        *)      exec "$@" ;;
    esac
}

# ─── Test validation ──────────────────────────────────────────────────────────
phase9_test_validate() {
    echo ""
    log "=== Test validation ==="
    local pass=true

    check() {
        local label="$1" path="$2" kind="${3:-f}"
        if [[ "$kind" == "f" && -f "$path" ]]; then
            log "  PASS  $label"
        elif [[ "$kind" == "d" && -d "$path" ]]; then
            log "  PASS  $label"
        elif [[ "$kind" == "x" && -x "$path" ]]; then
            log "  PASS  $label"
        else
            err "  FAIL  $label  ($path)"
            pass=false
        fi
    }

    # Root files
    check ".gitignore"          "$PROJECT_DIR/.gitignore"
    check ".gitattributes"      "$PROJECT_DIR/.gitattributes"
    check "CLAUDE.md"           "$PROJECT_DIR/CLAUDE.md"
    check "AGENTS.md"           "$PROJECT_DIR/AGENTS.md"
    check "README.md"           "$PROJECT_DIR/README.md"
    check "requirements.txt"    "$PROJECT_DIR/requirements.txt"
    [[ -f "$TEMPLATE_DIR/project/run.sh" ]] && check "run.sh" "$PROJECT_DIR/run.sh"
    check "test.sh"             "$PROJECT_DIR/test.sh"
    check ".env.example"        "$PROJECT_DIR/.env.example"
    check "connect.ps1"         "$PROJECT_DIR/connect.ps1"
    check "connect.sh"          "$PROJECT_DIR/connect.sh"      x

    # Directories
    if [[ -d "$TEMPLATE_DIR/project/src" ]]; then
        check "src/${PROJECT_NAME//-/_}/"   "$PROJECT_DIR/src/${PROJECT_NAME//-/_}"  d
    else
        if [[ ! -e "$PROJECT_DIR/src" ]]; then log "  PASS  no src/ (template has none)"; else err "  FAIL  src/ created, but templates/$TEMPLATE_NAME has none"; pass=false; fi
    fi
    check "tests/"              "$PROJECT_DIR/tests"             d
    check "docs/"               "$PROJECT_DIR/docs"              d
    check "tasks/"              "$PROJECT_DIR/tasks"             d
    check "responses/"          "$PROJECT_DIR/responses"         d
    check ".venv/"              "$PROJECT_DIR/.venv"             d

    # Claude config
    check "settings.json"       "$PROJECT_DIR/.claude/settings.json"
    check "hooks/ dir"          "$PROJECT_DIR/.claude/hooks"         d
    check "rules/ dir"          "$PROJECT_DIR/.claude/rules"         d

    # Hooks executable
    for hook in "$PROJECT_DIR/.claude/hooks/"*.sh; do
        [[ -e "$hook" ]] || continue
        check "hook +x $(basename "$hook")" "$hook" x
    done

    # settings.json valid JSON
    if jq empty "$PROJECT_DIR/.claude/settings.json" 2>/dev/null; then
        log "  PASS  settings.json valid JSON"
    else
        err "  FAIL  settings.json invalid JSON"
        pass=false
    fi

    # tasks stubs
    check "tasks/todo.md"           "$PROJECT_DIR/tasks/todo.md"

    # Local repo has scaffold commit
    if git -C "$PROJECT_DIR" log --oneline 2>/dev/null | grep -q "Initial project scaffold"; then
        log "  PASS  local repo scaffold commit"
    else
        err "  FAIL  local repo missing scaffold commit"
        pass=false
    fi

    # tests/ ships only in the dev repo; the public tree has no input suite.
    if [[ -f "$BOOTSTRAP_DIR/tests/test-input.sh" ]]; then
        if ! bash "$BOOTSTRAP_DIR/tests/test-input.sh"; then
            pass=false
        fi
    else
        log "  SKIP  input suite (tests/test-input.sh not in this tree)"
    fi

    # Name validation
    test_name() {
        local name="$1" expect="$2"
        if ( validate_name "$name" 2>/dev/null ); then
            local result="valid"
        else
            local result="invalid"
        fi
        if [[ "$result" == "$expect" ]]; then
            log "  PASS  name '$name' -> $result"
        else
            err "  FAIL  name '$name' expected $expect, got $result"
            pass=false
        fi
    }
    test_name "my_tool"      valid
    test_name "agent2024"    valid
    test_name "a"            valid
    test_name "abc_123"      valid
    test_name "my-tool"          valid
    test_name "claude-skill-go"  valid
    test_name "tool-"            invalid
    test_name "my--tool"         invalid
    test_name "MyTool"           invalid
    test_name "UPPER"            invalid
    test_name "2bad"             invalid
    test_name "_bad"             invalid
    test_name "bad name"         invalid
    test_name "bad@name"         invalid
    test_name "bad.name"         invalid

    # .mkproj registry tests
    if [[ -f "$PROJECT_DIR/.mkproj" ]]; then
        log "  PASS  .mkproj created"
    else
        err "  FAIL  .mkproj missing"
        pass=false
    fi
    if jq empty "$PROJECT_DIR/.mkproj" 2>/dev/null; then
        log "  PASS  .mkproj valid JSON"
    else
        err "  FAIL  .mkproj invalid JSON"
        pass=false
    fi
    local mkproj_ver; mkproj_ver="$(jq -r '.mkproj_version' "$PROJECT_DIR/.mkproj" 2>/dev/null)"
    if [[ "$mkproj_ver" == "$MKPROJ_VERSION" ]]; then
        log "  PASS  .mkproj version $mkproj_ver"
    else
        err "  FAIL  .mkproj version mismatch: got '$mkproj_ver', expected '$MKPROJ_VERSION'"
        pass=false
    fi
    local claude_md_status; claude_md_status="$(jq -r '.files["CLAUDE.md"].status // "missing"' "$PROJECT_DIR/.mkproj" 2>/dev/null)"
    if [[ "$claude_md_status" == "installed" ]]; then
        log "  PASS  .mkproj tracks CLAUDE.md"
    else
        err "  FAIL  .mkproj CLAUDE.md status: '$claude_md_status'"
        pass=false
    fi
    if grep -qxF ".mkproj" "$PROJECT_DIR/.gitignore"; then
        log "  PASS  .mkproj in .gitignore"
    else
        err "  FAIL  .mkproj missing from .gitignore"
        pass=false
    fi
    local wt_path
    for wt_path in .claude/worktrees/x/x .codex/worktrees/x/x .worktrees/x/x; do
        if git -C "$PROJECT_DIR" check-ignore -q --no-index -- "$wt_path"; then
            log "  PASS  ${wt_path%/x/x}/ ignored"
        else
            err "  FAIL  ${wt_path%/x/x}/ not ignored"
            pass=false
        fi
    done
    if grep -qxF '/t[A-Z]*' "$PROJECT_DIR/.gitignore"; then
        log "  PASS  /t[A-Z]* in .gitignore"
    else
        err "  FAIL  /t[A-Z]* missing from .gitignore"
        pass=false
    fi

    local tname_recorded; tname_recorded="$(jq -r '.template_name // empty' "$PROJECT_DIR/.mkproj" 2>/dev/null || true)"
    if [[ "$tname_recorded" == "$TEMPLATE_NAME" ]]; then
        log "  PASS  .mkproj template_name $tname_recorded"
    else
        err "  FAIL  .mkproj template_name: got '$tname_recorded', expected '$TEMPLATE_NAME'"
        pass=false
    fi

    # Every file in the template's project tree is installed, with placeholders filled in.
    local tpl_file tpl_rel tpl_count=0 tpl_missing=()
    while IFS= read -r -d '' tpl_file; do
        tpl_rel="$(template_to_project_path "$tpl_file")"
        [[ -n "$tpl_rel" ]] || continue
        agent_allows "$tpl_rel" "$(install_agent)" || continue
        tpl_count=$((tpl_count + 1))
        [[ -f "$PROJECT_DIR/$tpl_rel" ]] || tpl_missing+=("$tpl_rel")
    done < <(find "$TEMPLATE_DIR/project" -type f -print0 | sort -z)
    if (( ${#tpl_missing[@]} == 0 )); then
        log "  PASS  all $tpl_count files of templates/$TEMPLATE_NAME/project installed"
    else
        err "  FAIL  not installed from templates/$TEMPLATE_NAME/project: ${tpl_missing[*]}"
        pass=false
    fi
    if grep -rlF --exclude-dir=.git --exclude-dir=.venv '{{PROJECT_NAME}}' "$PROJECT_DIR" >/dev/null 2>&1; then
        err "  FAIL  {{PROJECT_NAME}} placeholder left in: $(grep -rlF --exclude-dir=.git --exclude-dir=.venv '{{PROJECT_NAME}}' "$PROJECT_DIR" | tr '\n' ' ')"
        pass=false
    else
        log "  PASS  no {{PROJECT_NAME}} placeholders left"
    fi

    # PowerShell files must parse. Skipped when pwsh is not installed.
    local ps_file ps_errors
    if command -v pwsh >/dev/null 2>&1; then
        while IFS= read -r -d '' ps_file; do
            if ps_errors="$(PS_FILE="$ps_file" pwsh -NoProfile -NonInteractive -Command '$t = $null; $e = $null; [void][System.Management.Automation.Language.Parser]::ParseFile($env:PS_FILE, [ref]$t, [ref]$e); if ($e) { $e | ForEach-Object { $_.ToString() }; exit 1 }' 2>&1)"; then
                log "  PASS  parses: ${ps_file#"$PROJECT_DIR"/}"
            else
                err "  FAIL  parse errors in ${ps_file#"$PROJECT_DIR"/}: $ps_errors"
                pass=false
            fi
        done < <(find "$PROJECT_DIR" \( -name .git -o -name .venv \) -prune -o -type f \( -name '*.ps1' -o -name '*.psm1' -o -name '*.psd1' \) -print0 | sort -z)
    fi

    # --version test
    local ver_out; ver_out="$(bash "$BOOTSTRAP_DIR/bootstrap.sh" --version 2>&1)"
    if [[ "$ver_out" == "mkproj $(mkproj_display_version)" && "$ver_out" == "mkproj $MKPROJ_VERSION"* ]]; then
        log "  PASS  --version output: $ver_out"
    else
        err "  FAIL  --version: expected 'mkproj $(mkproj_display_version)', got '$ver_out'"
        pass=false
    fi

    echo ""
    if [[ "$pass" == "true" ]]; then
        log "All checks passed. Bootstrap is working correctly."
    else
        err "One or more checks failed — see above."
    fi

    echo ""
    log "Cleaning up test artifacts..."
    log "Temporary artifacts will be removed by the test cleanup trap."
    [[ "$pass" == "true" ]]
}

run_update_mode() {
    local target="$PROJECT_DIR"
    [[ -d "$target" ]] || { err "Not a directory: $target"; return 1; }
    registry_exists "$target" || _is_claude_project "$target" || {
        err "Not a mkproj or Claude Code project: $target"; return 1
    }
    log "Updating: $target"

    if [[ -n "$FORCE_FILE" ]]; then
        log "  force-updating: $FORCE_FILE"
        apply_template_file "$target" "$FORCE_FILE"
        return $?
    fi

    update_project "$target"
}

run_safe_update_mode() {
    local target="$SCAN_DIR"
    [[ -d "$target" ]] || { err "Not a directory: $target"; return 1; }
    registry_exists "$target" || _is_claude_project "$target" || {
        err "Not a mkproj or Claude Code project: $target"; return 1
    }
    log "Safe-update: $target"
    SAFE_MODE=true update_project "$target"
}

run_check_mode() {
    local target="$SCAN_DIR"
    [[ -d "$target" ]] || { err "Not a directory: $target"; return 1; }
    registry_exists "$target" || {
        err "Not a mkproj project: $target"; return 1
    }
    log "Checking: $target"
    CHECK_MODE=true check_project "$target"
}

run_report_mode() {
    local target="$SCAN_DIR"
    [[ -d "$target" ]] || { err "Not a directory: $target"; return 1; }
    registry_exists "$target" || {
        err "Not a mkproj project: $target"; return 1
    }
    log "Generating report for: $target"
    local report_path
    report_path="$(generate_report "$target")"
    log "Report written: $report_path"
}

run_accept_mode() {
    local target="$PROJECT_DIR"
    [[ -d "$target" ]] || { err "Not a directory: $target"; return 1; }
    registry_exists "$target" || {
        err "Not a mkproj project: $target"; return 1
    }
    [[ -n "$ACCEPT_FILE" ]] || { err "--accept requires --file REL_PATH."; return 1; }
    local disk_path="$target/$ACCEPT_FILE"
    [[ -f "$disk_path" ]] || { err "File does not exist: $disk_path"; return 1; }
    local tier; tier="$(file_tier "$ACCEPT_FILE")"
    registry_set_file "$target" "$ACCEPT_FILE" \
        "$(current_template_hash "$ACCEPT_FILE")" \
        "$(sha256sum "$disk_path" | cut -d' ' -f1)" "installed" "$tier"
    log "Accepted: $ACCEPT_FILE (your version is now the baseline)"
}

run_restore_infra_mode() {
    local target="$SCAN_DIR"
    [[ -d "$target" ]] || { err "Not a directory: $target"; return 1; }
    registry_exists "$target" || {
        err "Not a mkproj project: $target"; return 1
    }
    restore_infra "$target"
}

run_list_tiers_mode() {
    local target="$SCAN_DIR"
    [[ -d "$target" ]] || { err "Not a directory: $target"; return 1; }
    registry_exists "$target" || {
        err "Not a mkproj project: $target"; return 1
    }
    list_tiers "$target"
}

run_scan_mode() {
    local attention=()
    local managed=() unmanaged=()
    while IFS= read -r line; do
        case "$line" in
            managed:*)   managed+=("${line#managed:}") ;;
            unmanaged:*) unmanaged+=("${line#unmanaged:}") ;;
        esac
    done < <(scan_projects "$SCAN_DIR")

    # Nested project detection: flag any project path that lives inside another
    local nested_tmp; nested_tmp="$(mktemp)"
    printf '%s\n' "${managed[@]}" "${unmanaged[@]}" > "$nested_tmp"
    local nested_found=false
    local nested_report="$BOOTSTRAP_DIR/responses/internal/nested-project-candidates.md"
    while IFS=: read -r _ parent child; do
        if [[ "$nested_found" == false ]]; then
            nested_found=true
            warn "NESTED PROJECTS DETECTED -- manual extraction recommended"
            printf '# Nested project candidates\nDetected by mkproj scan on %s\nManual extraction needed: move each nested project to its own top-level directory.\n\n' \
                "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$nested_report"
        fi
        warn "  PARENT: $parent"
        warn "  NESTED: $child"
        printf '## Nested pair\nPARENT: %s\nNESTED: %s\nACTION NEEDED: move nested project to ~/Projects/%s\n\n' \
            "$parent" "$child" "$(basename "$child")" >> "$nested_report"
    done < <(detect_nested_projects "$nested_tmp")
    rm -f "$nested_tmp"
    [[ "$nested_found" == true ]] && warn "Full list: $nested_report"

    local gate skipped=0
    # Once here: the gate runs in a subshell and update_project reads the gate in a subshell, which would rebuild the index per project.
    _au_build_live_index
    for d in "${managed[@]}"; do
        log "=== $d ==="
        if gate="$(scan_gate "$d")"; then
            warn "  skipped: $gate"
            skipped=$((skipped + 1))
            continue
        fi
        update_project "$d" || attention+=("$d")
    done

    if (( ${#unmanaged[@]} )); then
        printf '\nClaude Code projects (not managed by mkproj):\n'
        for d in "${unmanaged[@]}"; do
            printf '  %s\n' "$d"
            if gate="$(scan_gate "$d")"; then
                warn "  skipped: $gate"
                skipped=$((skipped + 1))
            elif [[ "$YES_MODE" == true ]]; then
                adopt_project "$d"
            else
                local adopt_ans
                read_choice adopt_ans "  Adopt this project? [y/N]: " n yYnN
                [[ "${adopt_ans,,}" == y ]] && adopt_project "$d"
            fi
        done
    fi
    if (( skipped > 0 )); then
        warn "$skipped project(s) skipped, nothing written. Commit or close the session, then scan again."
    fi

    if (( ${#attention[@]} )); then
        err "${#attention[@]} project(s) need attention, see the messages above:"
        for d in "${attention[@]}"; do err "  $d"; done
        # A direct exit: the ERR trap would report a crash.
        exit 1
    fi
}

run_status_mode() {
    local managed=() unmanaged=()
    while IFS= read -r line; do
        case "$line" in
            managed:*)   managed+=("${line#managed:}") ;;
            unmanaged:*) unmanaged+=("${line#unmanaged:}") ;;
        esac
    done < <(scan_projects "$SCAN_DIR")

    local exit_code=0
    printf '\nManaged projects (%d):\n' "${#managed[@]}"
    for d in "${managed[@]}"; do
        local inst_ver changes
        inst_ver="$(registry_read "$d" '.mkproj_version // "?"')"
        changes=0
        local st_agent; st_agent="$(registry_agent "$d")"
        while IFS= read -r -d '' f; do
            local rel; rel="$(template_to_project_path "$f")"
            [[ -n "$rel" ]] || continue
            agent_allows "$rel" "${st_agent:-none}" || continue
            local dec; dec="$(file_update_decision "$d" "$rel")"
            [[ "$dec" == "auto_update" || "$dec" == "conflict" || "$dec" == "overwrite_default" ]] && (( changes++ )) || true
        done < <(find "$TEMPLATES_DIR" -type f \( ! -path "*/backups/*" ! -name "*.bak" ! -name ".mkproj-manifest.json" \) -print0)
        (( changes > 0 )) && exit_code=2 || true
        local status_str
        if (( changes == 0 )); then
            status_str="up to date"
        else
            status_str="$changes files pending"
        fi
        printf '  %-30s  installed %-8s  current %-8s  %s\n' \
            "$(basename "$d")" "$inst_ver" "$MKPROJ_VERSION" "$status_str"
    done

    if (( ${#unmanaged[@]} )); then
        printf '\nClaude Code projects (not managed, %d):\n' "${#unmanaged[@]}"
        for d in "${unmanaged[@]}"; do
            printf '  %-30s  no .mkproj -- run: mkproj --adopt %s\n' \
                "$(basename "$d")" "$(basename "$d")"
            exit_code=2
        done
    fi

    return "$exit_code"
}

run_pending_mode() {
    local managed=()
    while IFS= read -r line; do
        [[ "$line" == managed:* ]] && managed+=("${line#managed:}")
    done < <(scan_projects "$SCAN_DIR")

    local found=false
    for d in "${managed[@]}"; do
        registry_exists "$d" || continue
        while IFS= read -r rel; do
            local st; st="$(registry_file_status "$d" "$rel")"
            [[ "$st" == "deferred" ]] || continue
            found=true
            log "Pending: $d / $rel"
            local choice; choice="$(show_conflict_ui "$d" "$rel")"
            case "$choice" in
                u) apply_template_file "$d" "$rel" ;;
                k) registry_set_file "$d" "$rel" \
                       "$(current_template_hash "$rel")" \
                       "$(sha256sum "$d/$rel" | cut -d' ' -f1)" "installed" ;;
                d) : ;;
                s) return 0 ;;
            esac
        done < <(registry_all_files "$d")
    done

    [[ "$found" == true ]] || log "No pending decisions found under $SCAN_DIR."
}

run_migrate_mode() {
    local target="$PROJECT_DIR" migrate_flags=()
    [[ "$MIGRATE_APPLY" == true ]]     && migrate_flags+=(--apply)
    [[ "$MIGRATE_PORCELAIN" == true ]] && migrate_flags+=(--porcelain)
    [[ -d "$target" ]] || { err "Not a directory: $target"; return 1; }
    registry_exists "$target" || { err "No .mkproj found in $target"; return 1; }
    # exit 1 means "diffs found" (not an error); exit 0 means all unchanged.
    # Propagate as the script's own exit code without triggering the error trap.
    migrate_project "$target" "${migrate_flags[@]}" || exit $?
}

run_reap_mode() {
    local target="$PROJECT_DIR"
    [[ -d "$target" ]] || { err "Not a directory: $target"; return 1; }
    registry_exists "$target" || { err "No .mkproj found in $target"; return 1; }
    reap_project "$target" "$MIGRATE_APPLY" "$MIN_AGE_DAYS"
}

run_rename_prefix_mode() {
    local root="$SCAN_DIR"
    [[ -d "$root" ]] || { err "Not a directory: $root"; return 1; }
    rename_prefix_scan "$root" "$MIGRATE_APPLY"
}

run_audit_mode() {
    [[ -d "$SCAN_DIR" ]] || { err "Not a directory: $SCAN_DIR"; return 1; }
    audit_run "$SCAN_DIR" "$MIGRATE_PORCELAIN" "$QUIET"
}

run_protect_mode() {
    [[ -d "$SCAN_DIR" ]] || { err "Not a directory: $SCAN_DIR"; return 1; }
    if [[ "$MODE" == protect ]]; then audit_protect "$SCAN_DIR" true; else audit_protect "$SCAN_DIR" false; fi
}

run_dedupe_md_mode() {
    local target="$PROJECT_DIR"
    [[ -d "$target" ]] || { err "Not a directory: $target"; return 1; }
    dedupe_md "$target" "$MIGRATE_APPLY"
}

run_connect_mode() {
    local target agent
    target="$(realpath -- "$PROJECT_DIR")" || return 1
    [[ -d "$target" ]] || { err "Not a directory: $target"; return 1; }
    case "${LAUNCH_AGENT:-ask}" in
        claude|codex|none) agent="$LAUNCH_AGENT" ;;
        *) agent="$(registry_agent "$target")" ;;
    esac
    connect_write "$target" "${agent:-none}"
}

run_adopt_mode() {
    local target="$PROJECT_DIR"
    [[ -d "$target" ]] || { err "Not a directory: $target"; return 1; }
    if registry_exists "$target"; then
        log "Already managed: $target"
        return 0
    fi
    _is_claude_project "$target" || {
        err "No .claude/ or CLAUDE.md found in: $target"; return 1
    }
    adopt_project "$target"
}

# ─── Main ─────────────────────────────────────────────────────────────────────
main() {
    CURRENT_PHASE=preflight
    phase1_preflight
    local lock_dir lock_key
    if [[ "$TEST_MODE" == true ]]; then lock_dir="$TEST_ROOT/locks"; else lock_dir="/tmp/mkproj-locks-$UID"; fi
    [[ ! -L "$lock_dir" ]] || { err "Refusing symlinked lock directory."; return 1; }
    (umask 077; mkdir -p -- "$lock_dir")
    [[ -O "$lock_dir" ]] || { err "Lock directory belongs to another user."; return 1; }
    chmod 700 "$lock_dir"
    lock_key="$(printf '%s' "$PROJECT_DIR" | sha256sum | cut -d' ' -f1)"
    exec {LOCK_FD}>"$lock_dir/$lock_key"
    flock -n "$LOCK_FD" || { err "Another mkproj instance owns this project."; return 1; }
    if [[ "$SETUP_LOCAL_REPO" == true ]]; then
        lock_key="$(printf '%s' "bare:$BARE_REPO" | sha256sum | cut -d' ' -f1)"
        exec {BARE_LOCK_FD}>"$lock_dir/$lock_key"
        flock -n "$BARE_LOCK_FD" || { err "Another mkproj instance owns the bare destination."; return 1; }
    fi
    # Maintenance and adopt modes are dispatched at the top-level case BEFORE
    # main() runs, so they skip phase1_preflight. Only `update` and `accept`
    # stay here because they can legitimately need the bootstrap-style checks.
    case "$MODE" in
        update)        run_update_mode;        exit $? ;;
        accept)        run_accept_mode;        exit $? ;;
    esac
    check_project_repo
    check_repo_destination
    mkdir -p -- "$PROJECT_DIR"
    CURRENT_PHASE=git; phase2_git
    CURRENT_PHASE=python; phase3_python
    CURRENT_PHASE=files; phase4_root_files
    CURRENT_PHASE=claude; phase5_claude_config
    CURRENT_PHASE=structure; phase6_structure
    CURRENT_PHASE=guards; configure_git_guards
    CURRENT_PHASE=verify; phase9_verify
    CURRENT_PHASE=global; phase7_global
    CURRENT_PHASE=commit; phase8_commit
    if [[ "$TEST_MODE" == true ]]; then
        phase9_test_validate
    else
        log "Bootstrap complete: $PROJECT_DIR"
        printf '\nTip: run /audit in Claude Code once you have a working draft.\n     See docs/skills.md in your new project for details.\n\n'
        flock -u "$LOCK_FD"
        if [[ -n "${BARE_LOCK_FD:-}" ]]; then flock -u "$BARE_LOCK_FD"; fi
        CURRENT_PHASE=launch
        launch_agent
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    set -E
    trap 'status=$?; err "mkproj failed in phase $CURRENT_PHASE (line $LINENO, exit $status). Existing project data and backups are retained."; exit "$status"' ERR
    initialize "$@"
    case "$MODE" in
        help)            usage ;;
        version)         printf 'mkproj %s\n' "$(mkproj_display_version)" ;;
        list-templates)  list_templates ;;
        doctor)          doctor ;;
        diagnose-hooks)  diagnose_hooks; exit $? ;;
        dry-run)         dry_run ;;
        # Maintenance modes: dispatched here so they skip phase1_preflight.
        # (G-003 Bug B: preflight read $PROJECT_NAME which is unset for these.)
        scan)
            if [[ "$PRIVACY_SCAN" == true ]]; then
                run_privacy_scan_mode || exit $?
            else
                run_scan_mode
            fi ;;
        check)           run_check_mode ;;
        status)          run_status_mode || exit $? ;;
        pending)         run_pending_mode ;;
        safe-update)     run_safe_update_mode ;;
        report)          run_report_mode ;;
        restore-infra)   run_restore_infra_mode ;;
        list-tiers)      run_list_tiers_mode ;;
        # adopt: enrolls an existing project with real commits. phase1_preflight's
        # check_project_repo refuses projects with real history, so adopt also
        # dispatches here. PROJECT_DIR was already set by initialize. (G-010)
        adopt)           run_adopt_mode ;;
        migrate)         run_migrate_mode ;;
        reap)            run_reap_mode ;;
        rename-prefix)   run_rename_prefix_mode ;;
        dedupe-md)       run_dedupe_md_mode ;;
        audit)           run_audit_mode || exit $? ;;
        protect|unprotect) run_protect_mode ;;
        connect)         run_connect_mode || exit $? ;;
        delete)          run_delete_mode || exit $? ;;
        *)               main ;;
    esac
fi

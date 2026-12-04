#!/usr/bin/env bash
# connect.sh -- mkproj connect: write connect.ps1 (Windows) and connect.sh (Linux, macOS) into a project.
#
# Each script opens, or re-attaches to, a screen session on the mkproj host that runs the agent for
# THAT project, over ssh. A client with the project folder mounted runs the script from the project
# root. Setup writes both files for every new project. `mkproj connect [DIR]` writes them for an
# existing project, and writes them again after the host, the user or the folder name changes.
#
# What goes into the scripts (all fixed when they are written, so one template serves every name):
#   host, user   ~/.config/mkproj/remote.conf (host=, user=). Written from this machine on first use.
#                MKPROJ_REMOTE_HOST and MKPROJ_REMOTE_USER override the file, at write time and at run time.
#   folder       the project folder on this host. The usual ~/Projects/NAME is written as ~/Projects/NAME.
#   session      NAME-rc (not NAME: setup starts a plain agent in a screen session named NAME).
#   command      claude remote-control for claude, none and unset; codex for codex.
#
# The scripts hold the host name, so they are listed in the project's .gitignore and never reach a remote.
# A script that was edited is backed up to backups/connect-TIMESTAMP/ (verified) before it is replaced.

# connect_conf_file  Path of the file that holds the host and the user.
connect_conf_file() {
    printf '%s/remote.conf\n' "${MKPROJ_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/mkproj}"
}

# _connect_conf_get KEY  Value of KEY= in the conf file, or nothing.
_connect_conf_get() {
    local f; f="$(connect_conf_file)"
    if [[ -f "$f" ]]; then sed -n "s/^$1=//p" "$f" | head -n 1; fi
    return 0
}

# connect_load_remote  Sets CONNECT_HOST and CONNECT_USER. Creates the conf file when it is missing.
connect_load_remote() {
    local f host user
    f="$(connect_conf_file)"
    if [[ ! -f "$f" ]]; then
        host="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"
        if [[ -z "$host" ]]; then host="$(hostname -f 2>/dev/null || hostname)"; fi
        user="$(id -un)"
        (umask 077; mkdir -p -- "$(dirname -- "$f")"
         printf '# mkproj connect: the ssh target that connect.ps1 and connect.sh use.\n# Edit, then run: mkproj connect [DIR]\nhost=%s\nuser=%s\n' "$host" "$user" > "$f")
        log "  wrote $f (host=$host user=$user). Edit it if clients reach this machine by another name."
    fi
    CONNECT_HOST="${MKPROJ_REMOTE_HOST:-$(_connect_conf_get host)}"
    CONNECT_USER="${MKPROJ_REMOTE_USER:-$(_connect_conf_get user)}"
    if [[ ! "$CONNECT_HOST" =~ ^[A-Za-z0-9][A-Za-z0-9._:-]*$ ]]; then
        err "connect: host is missing or not valid in $f (use letters, digits, dot, colon, hyphen)."; return 1
    fi
    if [[ ! "$CONNECT_USER" =~ ^[a-z_][a-z0-9_-]*$ ]]; then
        err "connect: user is missing or not valid in $f."; return 1
    fi
}

# _connect_remote_dir DIR  The folder as the remote shell must write it.
_connect_remote_dir() {
    local dir std name
    dir="$(realpath -- "$1")"; name="$(basename -- "$dir")"
    std="$HOME/Projects/$name"
    if [[ -d "$std" && "$(realpath -- "$std")" == "$dir" ]]; then dir="$std"; fi
    case "$dir" in
        "$HOME"/*) printf '~/%s\n' "${dir#"$HOME"/}" ;;
        *)         printf '%s\n' "$dir" ;;
    esac
}

# _connect_ps1 HOST USER SESSION DIR COMMAND  Prints connect.ps1 (ASCII, LF; Windows PowerShell 5.1 and 7).
_connect_ps1() {
    local tpl
    read -r -d '' tpl <<'EOF' || true
<#
.SYNOPSIS
    Open, or re-attach to, the remote agent session for this project on its mkproj host.
.DESCRIPTION
    Written by "mkproj connect". Run it from the project folder, or from anywhere:
        .\connect.ps1
    It uses ssh to start (or re-attach to) the screen session "@@SESSION@@" on @@HOST@@,
    changes to @@DIR@@ and runs: @@COMMAND@@
    Close the window to leave the session running. Run the script again to return to it.
    Needs the Windows "OpenSSH Client" feature. To change a value, edit the param block below,
    or run "mkproj connect" on the host again after you edit ~/.config/mkproj/remote.conf.
    This file names the host, so the project .gitignore keeps it out of git.
.PARAMETER HostName
    The ssh host. The environment variable MKPROJ_REMOTE_HOST overrides the default.
.PARAMETER User
    The ssh user. The environment variable MKPROJ_REMOTE_USER overrides the default.
#>
[CmdletBinding()]
param(
    [string]$HostName = '@@HOST@@',
    [string]$User = '@@USER@@',
    [string]$Session = '@@SESSION@@',
    [string]$RemoteDir = '@@DIR@@',
    [string]$AgentCommand = '@@COMMAND@@'
)

$ErrorActionPreference = 'Stop'

if ($env:MKPROJ_REMOTE_HOST -and -not $PSBoundParameters.ContainsKey('HostName')) { $HostName = $env:MKPROJ_REMOTE_HOST }
if ($env:MKPROJ_REMOTE_USER -and -not $PSBoundParameters.ContainsKey('User')) { $User = $env:MKPROJ_REMOTE_USER }

if (-not (Get-Command ssh -ErrorAction SilentlyContinue)) {
    Write-Error 'ssh was not found. Add the Windows "OpenSSH Client" optional feature, then run this again.'
    exit 1
}

# screen -dRR: re-attach to the session if it exists (detaching it from any other terminal), else create it.
# The remote command has only single quotes inside, so Windows PowerShell 5.1 and 7 pass it as one argument.
$remote = "screen -dRR -S $Session bash -c 'cd $RemoteDir && $AgentCommand'"
& ssh -t "$User@$HostName" $remote
exit $LASTEXITCODE
EOF
    tpl="${tpl//@@HOST@@/$1}"; tpl="${tpl//@@USER@@/$2}"; tpl="${tpl//@@SESSION@@/$3}"
    tpl="${tpl//@@DIR@@/$4}"; tpl="${tpl//@@COMMAND@@/$5}"
    printf '%s\n' "$tpl"
}

# _connect_sh HOST USER SESSION DIR COMMAND  Prints connect.sh.
_connect_sh() {
    local tpl
    read -r -d '' tpl <<'EOF' || true
#!/usr/bin/env bash
# Open, or re-attach to, the remote agent session for this project on its mkproj host.
# Written by "mkproj connect". Run it from anywhere:  ./connect.sh
# It uses ssh to start (or re-attach to) the screen session "@@SESSION@@" on @@HOST@@,
# changes to @@DIR@@ and runs: @@COMMAND@@
# Close the terminal to leave the session running. Run the script again to return to it.
# To change a value, edit it below, or run "mkproj connect" on the host again after you edit
# ~/.config/mkproj/remote.conf. This file names the host, so the project .gitignore keeps it out of git.
set -euo pipefail

HOST="${MKPROJ_REMOTE_HOST:-@@HOST@@}"
USER_NAME="${MKPROJ_REMOTE_USER:-@@USER@@}"
SESSION='@@SESSION@@'
REMOTE_DIR='@@DIR@@'
AGENT_COMMAND='@@COMMAND@@'

command -v ssh >/dev/null 2>&1 || { echo "connect: ssh was not found." >&2; exit 1; }

# screen -dRR: re-attach to the session if it exists (detaching it from any other terminal), else create it.
exec ssh -t "$USER_NAME@$HOST" "screen -dRR -S $SESSION bash -c 'cd $REMOTE_DIR && $AGENT_COMMAND'"
EOF
    tpl="${tpl//@@HOST@@/$1}"; tpl="${tpl//@@USER@@/$2}"; tpl="${tpl//@@SESSION@@/$3}"
    tpl="${tpl//@@DIR@@/$4}"; tpl="${tpl//@@COMMAND@@/$5}"
    printf '%s\n' "$tpl"
}

# _connect_put FILE CONTENT MODE BACKUP_DIR  Writes FILE; backs up a different existing file first.
_connect_put() {
    local f="$1" content="$2" mode="$3" backup_dir="$4"
    if [[ -f "$f" ]]; then
        if [[ "$(cat -- "$f")" == "$content" ]]; then return 0; fi
        mkdir -p -- "$backup_dir"
        cp --preserve=all -- "$f" "$backup_dir/$(basename -- "$f")"
        if ! cmp -s -- "$f" "$backup_dir/$(basename -- "$f")"; then
            err "connect: backup of $f failed; not replaced."; return 1
        fi
        log "  backed up $(basename -- "$f") -> $backup_dir/"
    fi
    printf '%s\n' "$content" > "$f"
    chmod "$mode" -- "$f"
    log "  wrote $(basename -- "$f")"
}

# connect_write DIR AGENT  Writes connect.ps1 and connect.sh in DIR. AGENT: claude, codex or none.
connect_write() {
    local dir name agent="${2:-none}" rdir cmd session ps1 sh ts line gi
    dir="$(realpath -- "$1")"; name="$(basename -- "$dir")"
    if [[ ! "$name" =~ ^[a-z][a-z0-9_-]*$ ]]; then
        err "connect: folder name '$name' is not a valid project name."; return 1
    fi
    rdir="$(_connect_remote_dir "$dir")"
    if [[ ! "$rdir" =~ ^[A-Za-z0-9._/~+-]+$ ]]; then
        err "connect: folder path has characters the scripts cannot carry: $rdir"; return 1
    fi
    case "$agent" in
        codex) cmd="codex" ;;
        *)     cmd="claude remote-control" ;;
    esac
    session="$name-rc"
    connect_load_remote || return 1
    ps1="$(_connect_ps1 "$CONNECT_HOST" "$CONNECT_USER" "$session" "$rdir" "$cmd")"
    sh="$(_connect_sh "$CONNECT_HOST" "$CONNECT_USER" "$session" "$rdir" "$cmd")"
    ts="$(date -u +%Y%m%d-%H%M%S)"
    _connect_put "$dir/connect.ps1" "$ps1" 644 "$dir/backups/connect-$ts" || return 1
    _connect_put "$dir/connect.sh" "$sh" 755 "$dir/backups/connect-$ts" || return 1
    gi="$dir/.gitignore"
    if [[ -f "$gi" ]]; then
        for line in connect.ps1 connect.sh; do
            if ! grep -qxF -- "$line" "$gi"; then printf '%s\n' "$line" >> "$gi"; log "  .gitignore: added $line"; fi
        done
    fi
    log "  connect: $CONNECT_USER@$CONNECT_HOST, session $session, folder $rdir, command: $cmd"
}

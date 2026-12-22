#!/bin/bash
# One-shot setup for running multiple Claude Code accounts side by side in
# VSCode, with every account sharing the same sessions, so when one account
# hits a usage limit you open another and resume the same session.
#
# Generic/portable: uses "default", "claude1", "claude2" as account names,
# so this works on any machine regardless of what the accounts are for.
#
# Safe to re-run: creates dirs/files if missing, never overwrites an
# existing switchclaude.sh, never touches account credentials/config
# (.credentials.json, .claude.json), never deletes extensions.
#
# Sets up:
#   ~/.claude-shared/{projects,file-history}
#                                  - the ONE session store. Each account's
#                                    projects/ and file-history/ becomes a
#                                    symlink to it. Sessions an account
#                                    already had are merged in first, and
#                                    the originals are moved to
#                                    ~/.claude-sessions-backup-<timestamp>/
#   ~/.local/bin/switchclaude.sh   - interactive terminal account picker
#   ~/.bashrc additions:
#     sclaude                      - run switchclaude.sh
#     code / code-1 / code-2       - open VSCode as that account
#   Per account VSCode (~/.vscode-claude1, ~/.vscode-claude2):
#     own extensions folder        - filled with your normal VSCode's extensions
#                                     (+ Claude Code). Skip with
#                                     CLAUDE_SETUP_SKIP_EXTENSIONS=1
#     window title tag             - [Claude 1] / [Claude 2]
#
# Why each account has its own --extensions-dir: if all windows share
# ~/.vscode/extensions, an extension update in one window deletes the old
# version another window still points at, and that extension (Claude Code
# updates almost daily) shows as invalid/disabled there until reinstalled.
#
# Accounts covered: default, claude1, claude2
# Add a new account: add its config dir to SESSION_ACCOUNTS below, its
# alias to the .bashrc block and a setup_account_vscode line, then re-run.

set -e

mkdir -p "$HOME/.local/bin"
mkdir -p "$HOME/.config/claude1"
mkdir -p "$HOME/.config/claude2"

# ---------------------------------------------------------------------------
# 1. Interactive terminal account picker (~/.local/bin/switchclaude.sh)
# ---------------------------------------------------------------------------
if [[ ! -f "$HOME/.local/bin/switchclaude.sh" ]]; then
    cat > "$HOME/.local/bin/switchclaude.sh" <<'EOF'
#!/bin/bash

echo "==============================="
echo "   Select Claude Account       "
echo "==============================="
echo "1) Claude 1 (~/.config/claude1)"
echo "2) Claude 2 (~/.config/claude2)"
echo "3) Exit"
echo "------------------------------="
read -p "Enter choice [1-3]: " choice

case $choice in
    1)
        export CLAUDE_CONFIG_DIR="$HOME/.config/claude1"
        echo -e "\n[+] Switched to Claude 1 account."
        claude
        ;;
    2)
        export CLAUDE_CONFIG_DIR="$HOME/.config/claude2"
        echo -e "\n[+] Switched to Claude 2 account."
        claude
        ;;
    3)
        echo "Exiting."
        ;;
    *)
        echo "Invalid option."
        ;;
esac
EOF
    chmod +x "$HOME/.local/bin/switchclaude.sh"
    echo "[+] Installed ~/.local/bin/switchclaude.sh"
else
    echo "[=] ~/.local/bin/switchclaude.sh already exists, leaving it alone"
fi

# ---------------------------------------------------------------------------
# 2. Shared sessions (~/.claude-shared) for every account
# ---------------------------------------------------------------------------
# Claude Code keeps sessions in $CLAUDE_CONFIG_DIR/projects (transcripts,
# project memory) and checkpoints in $CLAUDE_CONFIG_DIR/file-history, both
# keyed by session id. Pointing every account at one copy of each makes all
# sessions visible and resumable from any account. Logins stay per account.
SHARED="$HOME/.claude-shared"
SESSION_ACCOUNTS=("$HOME/.claude" "$HOME/.config/claude1" "$HOME/.config/claude2")
SHARED_DIRS=(projects file-history)

new_uuid() {
    if [[ -r /proc/sys/kernel/random/uuid ]]; then cat /proc/sys/kernel/random/uuid
    elif command -v uuidgen >/dev/null; then uuidgen | tr 'A-Z' 'a-z'
    else echo "Need /proc/sys/kernel/random/uuid or uuidgen" >&2; exit 1; fi
}

# a is a byte-prefix of b (b is the same session, continued further)
is_prefix() { cmp -s -n "$(stat -c %s "$1")" "$1" "$2"; }

# Merge one file of an account into the shared store
merge_file() {
    local src="$1" dst="$2" sub="$3" rel="$4"
    if [[ ! -e "$dst" ]]; then
        mkdir -p "$(dirname -- "$dst")"; cp -p "$src" "$dst"; return
    fi
    cmp -s "$src" "$dst" && return
    # Session transcript: projects/<project>/<session-id>.jsonl
    if [[ "$sub" == projects && "$rel" == */*.jsonl && "$rel" != */*/* ]]; then
        if is_prefix "$src" "$dst"; then return; fi
        if is_prefix "$dst" "$src"; then cp -p "$src" "$dst"; return; fi
        # Same session continued separately in two accounts: keep both, the
        # other branch as a new session id
        local sid new dir
        sid=$(basename -- "$src" .jsonl); new=$(new_uuid); dir=$(dirname -- "$dst")
        sed "s/$sid/$new/g" "$src" > "$dir/$new.jsonl"
        touch -r "$src" "$dir/$new.jsonl"
        [[ -d "$(dirname -- "$src")/$sid" ]] && cp -rp "$(dirname -- "$src")/$sid" "$dir/$new"
        echo "    diverged copy of session $sid kept as $new"
        return
    fi
    # Memory index: keep every entry from both
    if [[ "$(basename -- "$rel")" == MEMORY.md ]]; then
        awk 'NR==FNR { seen[$0]=1; print; next } !($0 in seen) { print }' "$dst" "$src" > "$dst.tmp"
        mv "$dst.tmp" "$dst"; return
    fi
    # Anything else: newest wins
    [[ "$src" -nt "$dst" ]] && cp -p "$src" "$dst"
    return 0
}

needs_link=0
for acc in "${SESSION_ACCOUNTS[@]}"; do
    for sub in "${SHARED_DIRS[@]}"; do
        [[ -L "$acc/$sub" ]] || needs_link=1
    done
done

if [[ "$needs_link" == 1 ]]; then
    if pgrep -x claude >/dev/null && [[ "${CLAUDE_SETUP_FORCE:-}" != 1 ]]; then
        echo "[!] Claude Code is running. Close every Claude / VSCode window and re-run"
        echo "    (or set CLAUDE_SETUP_FORCE=1 to go ahead anyway)."
        exit 1
    fi
    BACKUP="$HOME/.claude-sessions-backup-$(date +%Y%m%d-%H%M%S)"
    for sub in "${SHARED_DIRS[@]}"; do mkdir -p "$SHARED/$sub"; done
    for acc in "${SESSION_ACCOUNTS[@]}"; do
        mkdir -p "$acc"
        for sub in "${SHARED_DIRS[@]}"; do
            d="$acc/$sub"
            [[ -L "$d" ]] && continue
            if [[ -d "$d" ]]; then
                echo "[+] Merging $d into $SHARED/$sub"
                while IFS= read -r -d '' f; do
                    rel="${f#"$d"/}"
                    merge_file "$f" "$SHARED/$sub/$rel" "$sub" "$rel"
                done < <(find "$d" -type f -print0)
                mkdir -p "$BACKUP/$(basename "$acc")"
                mv "$d" "$BACKUP/$(basename "$acc")/$sub"
            fi
            ln -s "$SHARED/$sub" "$d"
        done
    done
    [[ -d "$BACKUP" ]] && echo "[+] Originals kept in $BACKUP (delete once you're happy)"
    echo "[+] All accounts now share sessions in $SHARED"
else
    echo "[=] Sessions already shared via $SHARED"
fi

# ---------------------------------------------------------------------------
# 3. .bashrc aliases (idempotent block, marked so re-runs replace cleanly)
# ---------------------------------------------------------------------------
BASHRC="$HOME/.bashrc"
START_MARK="# >>> claude-multi-account setup >>>"
END_MARK="# <<< claude-multi-account setup <<<"

BLOCK=$(cat <<EOF
$START_MARK
alias sclaude='source \$HOME/.local/bin/switchclaude.sh'

# Separate VSCode windows for Claude Code extension, one per account.
# Each has its own extensions folder so windows don't delete each other's.
# Sessions are shared by all accounts (~/.claude-shared).
alias code-1='CLAUDE_CONFIG_DIR="\$HOME/.config/claude1" code --user-data-dir="\$HOME/.vscode-claude1" --extensions-dir="\$HOME/.vscode-claude1/extensions"'
alias code-2='CLAUDE_CONFIG_DIR="\$HOME/.config/claude2" code --user-data-dir="\$HOME/.vscode-claude2" --extensions-dir="\$HOME/.vscode-claude2/extensions"'
$END_MARK
EOF
)

if grep -qF "$START_MARK" "$BASHRC" 2>/dev/null; then
    # Replace existing block between markers using sed (no python dependency)
    TMP_BASHRC=$(mktemp)
    sed "/^$(printf '%s' "$START_MARK" | sed 's/[.[\*^$/]/\\&/g')\$/,/^$(printf '%s' "$END_MARK" | sed 's/[.[\*^$/]/\\&/g')\$/d" "$BASHRC" > "$TMP_BASHRC"
    mv "$TMP_BASHRC" "$BASHRC"
    printf '\n%s\n' "$BLOCK" >> "$BASHRC"
    echo "[+] Updated existing claude-multi-account block in ~/.bashrc"
else
    printf '\n%s\n' "$BLOCK" >> "$BASHRC"
    echo "[+] Added claude-multi-account block to ~/.bashrc"
fi

# ---------------------------------------------------------------------------
# 4. Per-account VSCode: window title tag + own extensions folder
# ---------------------------------------------------------------------------
# Extensions to give every account: whatever your normal VSCode has, plus
# Claude Code. Read without python (grep the identifier ids).
EXT_IDS=(anthropic.claude-code)
SOURCE_LIST="$HOME/.vscode/extensions/extensions.json"
if [[ -f "$SOURCE_LIST" ]]; then
    while read -r id; do
        if [[ -n "$id" && " ${EXT_IDS[*]} " != *" $id "* ]]; then
            EXT_IDS+=("$id")
        fi
    done < <(grep -o '"identifier":{"id":"[^"]*"' "$SOURCE_LIST" | cut -d'"' -f6 | tr 'A-Z' 'a-z')
fi

setup_account_vscode() {
    local name="$1" title="$2"
    local udd="$HOME/.vscode-$name"
    local ext_dir="$udd/extensions" settings="$udd/User/settings.json"
    mkdir -p "$ext_dir" "$udd/User"

    # Window title tag so you can tell the windows apart (only on first setup)
    if [[ ! -f "$settings" ]]; then
        cat > "$settings" <<EOF
{
    "window.title": "[$title] \${dirty}\${activeEditorShort}\${separator}\${rootName}"
}
EOF
        echo "[+] $title: window title tag set"
    fi

    if [[ "${CLAUDE_SETUP_SKIP_EXTENSIONS:-}" == "1" ]]; then
        echo "[=] $title: skipping extensions (CLAUDE_SETUP_SKIP_EXTENSIONS=1)"
        return
    fi
    if ! command -v code >/dev/null; then
        echo "[!] $title: 'code' command not found, skipping extensions"
        return
    fi

    local id
    for id in "${EXT_IDS[@]}"; do
        # Already in this account's folder: leave it alone
        if compgen -G "$ext_dir/$id-[0-9]*" >/dev/null; then
            continue
        fi
        echo "[+] $title: installing $id"
        # Drop a stale list entry whose files are missing (else install says
        # "already installed"); harmless if there is none
        code --user-data-dir="$udd" --extensions-dir="$ext_dir" --uninstall-extension "$id" >/dev/null 2>&1 || true
        if ! code --user-data-dir="$udd" --extensions-dir="$ext_dir" --install-extension "$id" >/dev/null 2>&1; then
            echo "[!] $title: failed to install $id (re-run this script to retry)"
        fi
    done
    echo "[+] $title: extensions ready in $ext_dir"
}

echo "Setting up VSCode for each account (${#EXT_IDS[@]} extensions; first run downloads them, takes a few minutes)..."
setup_account_vscode claude1 "Claude 1"
setup_account_vscode claude2 "Claude 2"

# ---------------------------------------------------------------------------
# 5. Cheat sheet
# ---------------------------------------------------------------------------
cat > "$HOME/claude-accounts-cheatsheet.txt" <<'EOF'
CLAUDE MULTI-ACCOUNT CHEAT SHEET
================================

OPENING A PROJECT
-----------------
code       -> default account
code-1     -> Claude 1 account
code-2     -> Claude 2 account

Tells you which one you're in: the VSCode window title starts with
[Claude 1] or [Claude 2]. No tag = default account.

Each account has its own extensions (~/.vscode-claude1/extensions etc).
Install a new extension in each window you want it in. If one shows as
invalid/disabled, re-run setup-claude-multi-account.sh to repair it.


SESSIONS ARE SHARED BY ALL ACCOUNTS
-----------------------------------
Every account reads and writes the same sessions (~/.claude-shared).
Hit a usage limit? Close that window, open the project with another
account (code / code-1 / code-2) and pick the same session from the
Claude Code session list -- or `claude --resume` in a terminal.

Don't have the same session open in two windows at once: both write to
the same transcript and can garble it.

Logins stay separate per account; only sessions and checkpoints are shared.


TERMINAL-ONLY ACCOUNT SWITCH (no VSCode, just `claude` CLI)
--------------------------------------------------------------
sclaude   -> interactive menu, pick Claude 1 or Claude 2, drops you into `claude`
EOF
echo "[+] Wrote ~/claude-accounts-cheatsheet.txt"

echo ""
echo "Setup complete. Run:  source ~/.bashrc"
echo "Then try:  code-1   or   code-2   or   cat ~/claude-accounts-cheatsheet.txt"

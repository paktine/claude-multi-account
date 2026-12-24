# Claude Code: multiple accounts in VS Code (Linux and Windows)

Run two Claude Code accounts side by side in VS Code, each logged in, with no logging out and back in.
Every account sees the same chat sessions, so you can pick up a session from one account in the other.

- `code-1` opens VS Code as **Claude 1**, `code-2` as **Claude 2**, and plain `code` stays your normal account
- each window shows `[Claude 1]` / `[Claude 2]` in its title bar, so you always know which one you're in
- each account gets its own extensions folder, so an update in one window can't break the other
- sessions are shared: close one window, open the project with the other account, resume the same chat
- `sclaude` gives you an account picker for the `claude` command in the terminal

On Windows? Jump to [Windows](#windows).

## Install (Linux)

```bash
curl -fsSL https://raw.githubusercontent.com/paktine/claude-multi-account/main/setup-claude-multi-account.sh -o setup-claude-multi-account.sh
less setup-claude-multi-account.sh     # read it first: it's one plain bash file
bash setup-claude-multi-account.sh
source ~/.bashrc
```

Close every Claude Code / VS Code window before the first run (the script stops and tells you if one is open).
The first run copies your VS Code extensions into each account's folder, which takes a few minutes.

Then:

```bash
code-1 ~/my-project    # sign in to your first account in this window, once
code-2 ~/my-project    # sign in to your second account here, once
```

Both stay signed in from then on. A cheat sheet is written to `~/claude-accounts-cheatsheet.txt`.

## What it changes

| Where | What |
|---|---|
| `~/.config/claude1`, `~/.config/claude2` | one Claude Code config (and login) per account, via `CLAUDE_CONFIG_DIR` |
| `~/.vscode-claude1`, `~/.vscode-claude2` | one VS Code data folder per account, with its own `extensions/` |
| `~/.claude-shared/` | the one session store; each account's `projects/` and `file-history/` link here |
| `~/.bashrc` | a block between `# >>> claude-multi-account setup >>>` markers with the `code-1`, `code-2`, `sclaude` aliases |
| `~/.local/bin/switchclaude.sh` | the terminal account picker (left alone if you already have one) |

It never touches your logins (`.credentials.json`, `.claude.json`) and never deletes extensions.
Sessions you already had are merged into `~/.claude-shared/` first, and the originals are moved to
`~/.claude-sessions-backup-<date>/`, so nothing is lost. It's safe to run again: it only adds what's missing.

## Good to know

- Don't open the **same** session in two windows at the same time: both write to one transcript.
- Logins stay separate per account. Only sessions and checkpoints are shared.
- Need a third account? Add it to `SESSION_ACCOUNTS`, the `.bashrc` block and a `setup_account_vscode` line, then run it again.
- Skip the extension copy with `CLAUDE_SETUP_SKIP_EXTENSIONS=1 bash setup-claude-multi-account.sh`.
- Use accounts you're entitled to, within Anthropic's terms. This is meant for keeping separate accounts (work, personal, clients) open side by side.

## Undo (Linux)

Remove the marked block from `~/.bashrc`, and delete `~/.vscode-claude1`, `~/.vscode-claude2` and `~/.config/claude1`,
`~/.config/claude2` if you no longer want them. To un-share sessions, replace the `projects` / `file-history` links in
each account folder with a copy of `~/.claude-shared/projects` / `file-history`.

## Windows

Same setup, same commands, with a PowerShell script. Works in Windows PowerShell 5.1 (built in) and PowerShell 7.
You need VS Code; admin rights aren't needed.

### Install

Close every VS Code window, Claude terminal and the Claude desktop app first (the script stops and tells you if one is open).
Then, in a normal PowerShell window (not the VS Code terminal):

```powershell
irm https://raw.githubusercontent.com/paktine/claude-multi-account/main/setup-claude-multi-account.ps1 -OutFile setup-claude-multi-account.ps1
notepad setup-claude-multi-account.ps1     # read it first: it's one plain script
powershell -ExecutionPolicy Bypass -File .\setup-claude-multi-account.ps1
```

Open a **new** PowerShell window, then:

```powershell
code-1 C:\my-project    # sign in to your first account in this window, once
code-2 C:\my-project    # sign in to your second account here, once
```

`sclaude` works too, in PowerShell and Command Prompt. If `claude` isn't on your PATH, it uses the one inside the VS Code extension.

### What it changes

Everything is in your user folder (`%USERPROFILE%`).

| Where | What |
|---|---|
| `.config\claude1`, `.config\claude2` | one Claude Code config (and login) per account |
| `.vscode-claude1`, `.vscode-claude2` | one VS Code data folder per account, with its own copy of your extensions |
| `.claude-shared\` | the one session store; each account's `projects` and `file-history` are junctions to it |
| `.local\bin\` | `code-1.cmd`, `code-2.cmd` and `sclaude.cmd` (this folder is added to your user PATH) |
| `.claude-sessions-backup-<date>\` | your original sessions, moved here after merging |

Your logins are never touched, and it's safe to run again. Options: `-SkipExtensions`, `-SkipPath`, and `-Force` to run while Claude is open (not recommended).
To add a third account, add a line to `$Accounts` at the top of the script and run it again.

### Undo

Close VS Code and Claude, then replace the junctions with a real copy of your sessions:

```powershell
foreach ($d in 'projects', 'file-history') {
    cmd /c rmdir "$env:USERPROFILE\.claude\$d"     # removes only the junction, not your sessions
    Copy-Item "$env:USERPROFILE\.claude-shared\$d" "$env:USERPROFILE\.claude\$d" -Recurse
}
```

Do the same `rmdir` for `projects` and `file-history` in `.config\claude1` and `.config\claude2` before deleting those folders.
Then delete `.vscode-claude1`, `.vscode-claude2` and the three `.cmd` files in `.local\bin`.

Not affiliated with Anthropic. Claude and Claude Code are Anthropic's products.

MIT License · made by [Paktine](https://github.com/paktine)

# configfiles

[![CI](https://github.com/TropicMike/configfiles/actions/workflows/ci.yml/badge.svg)](https://github.com/TropicMike/configfiles/actions/workflows/ci.yml)

Personal configuration files and dotfiles for Linux, macOS, and Windows environments. Managed in version control for backup and synchronization across systems. Deployment is manual.

## Usage

Run `./deploy.sh` to deploy the shared and OS-specific config files to your home directory.

To install the files for the **root** user, run the script with `sudo` (e.g. `sudo ./deploy.sh`) — it then deploys to root's home directory instead of yours.

`./deploy.sh --dry-run` (`-n`) prints what would be installed, backed up, or merged without writing anything; `--help` lists the options.

Deploying also installs the OpenCode [`verify-config`](opencode/README.md#the-verify-config-skill) skill and, where `~/.opencode/bin` exists, puts `verify-config` on your `PATH`. Run it after editing OpenCode config to see which files were actually loaded and what model each agent resolves to.

On Windows, run `deploy.bat` (which delegates to `Windows\deploy.ps1`; run `Windows\setup.bat` first on a new machine). `deploy.bat --dry-run` (`-n`) and `--help` (`-h`) match `deploy.sh`.

The OpenCode config and skill are documented in full in [`opencode/README.md`](opencode/README.md) — the three-model workflow and its rationale, the `__AI_MEMORY_GLOB__` substitution and vault discovery, rollback to the two-agent config, and the `verify-config` skill's flags, exit codes, output, and per-platform behaviour.

## Files

### Shared (root directory)

| File | Description |
|------|-------------|
| `.aliases` | Shared aliases and shell functions, sourced by both bash and zsh; also checks in the background on each shell start for new upstream commits to this repo and prints a pull + deploy reminder (retry and clone-location details are documented in the file) |
| `.emacs` | Emacs config — wombat theme, cross-platform mono font, sh-mode for `.aliases`, 120x40 window, `uniq-lines` alias for `delete-duplicate-lines` |
| `claude-prompt.json` | Claude Code `statusLine` snippet pointing at `~/.claude/statusline.sh`. Both `deploy.sh` (via `jq`) and `Windows/deploy.ps1` (via PowerShell) merge it into `~/.claude/settings.json` (other settings are kept) — only when Claude Code is installed |
| `claude-statusline.sh` | The status line itself — colored user@host:dir matching the shell prompts, plus model, session cost and context-window usage; requires `jq`. Installed as `~/.claude/statusline.sh` by both `deploy.sh` and `deploy.bat` |
| `antigravity/GEMINI.md` | Global Antigravity agent rules (post-push CI verification and Obsidian `AI-memory` long-term memory conventions). Installed to `~/.gemini/config/GEMINI.md` by both `deploy.sh` and `deploy.bat` when Antigravity (`agy` or `~/.gemini`) is present |
| `antigravity/mcp_config.json` | Global Antigravity MCP server configuration — bridges Todoist's hosted MCP (`https://ai.todoist.net/mcp`) via `npx -y mcp-remote` so Todoist's OAuth 2.1 flow completes cleanly (requires Node.js and a one-time browser OAuth approval per machine; tokens are cached locally in `~/.mcp-auth/`). Installed to `~/.gemini/config/mcp_config.json` by both `deploy.sh` and `deploy.bat` when Antigravity (`agy` or `~/.gemini`) is present; on Windows, `npx` is rewritten to direct `node.exe` + `npx-cli.js` invocation when found |
| `zed/settings.json` | Zed editor settings — Zed base keymap, Gruvbox Light/Dark system theme, font sizes, Markdown preview on open, `file_types` mappings (`.aliases` as `Shell Script`, `.emacs` as `Elisp`), `auto_install_extensions` for syntax highlighting (`csv`, `dockerfile`, `elisp`, `git-firefly`, `html`, `ini`, `log`, `make`, `powershell`, `regedit`, `sql`, `ssh-config`, `toml`, `windows-batch`, `xml`), and the `antigravity-acp` registry external agent defaulting to `auto` mode. Installed to `~/.config/zed/settings.json` (Linux/macOS) or `%APPDATA%\Zed\settings.json` (Windows) when Zed is installed |
| `opencode/opencode.jsonc` | Global OpenCode config — the three-model workflow (`deepseek-v4.1-flash`, `glm-5.3`, `hy4-flash-free`) with an `__AI_MEMORY_GLOB__` placeholder filled in per machine, deployed only when `opencode` is installed. Details: [`opencode/README.md`](opencode/README.md#the-three-model-workflow) |
| `opencode/opencode.dual-agent.jsonc` | The earlier two-agent config (`deepseek41-flash` + `glm-advisor`), kept as the rollback target. **Not deployed** — see [Rolling back](opencode/README.md#rolling-back) |
| `opencode/skills/verify-config/` | Global OpenCode skill `verify-config` (`SKILL.md` + `scripts/verify_config.py`) — reports which config files were actually loaded and which model every agent resolves to; deployed to `<config dir>/skills/` and runs unchanged on Linux, macOS, and Windows. Details: [`opencode/README.md`](opencode/README.md#the-verify-config-skill) |
| `opencode/README.md` | Full documentation for the OpenCode section — the three-model workflow, `__AI_MEMORY_GLOB__` vault discovery, rollback, and `verify-config` flags, exit codes, and platform notes. Not deployed |

#### Aliases / Functions (`.aliases`)

| Alias/Function | Description |
|----------------|-------------|
| `e` | Open editor (emacs, or nano fallback) |
| `m` | `less` |
| `z` | `clear` |
| `md` | `mkdir` |
| `ls` | `ls --color` (Linux) / `ls -G` (macOS) |
| `lsd` | Long listing with color, sorted by time, paged; takes an optional path |
| `rmbak` | Delete Emacs backup (`*~`) and autosave (`#*#`) files in current directory |
| `hex` | `hexdump -C` |
| `rsync` | `rsync -aSP` (archive, sparse, progress + partial) |
| `open` | `xdg-open` (Linux only) |
| `bc` | `bc -l` (math library) |
| `ntop` | `bmon` network monitor |
| `ipa` | Show IP addresses for all interfaces |

#### OpenCode (`opencode/`)

`opencode/opencode.jsonc` configures a three-model workflow (`deepseek-v4.1-flash` as default/worker, `glm-5.3` for planning and `#advisor` reviews, `hy4-flash-free` for `explore`/`title`/`summary`/`compaction`) and injects the local Obsidian vault's `AI-memory/*.md` glob at deploy time (`OBSIDIAN_VAULT` overrides discovery). The bundled `verify-config` skill queries the running OpenCode service to show effective config precedence and resolved agent models (`--dir`, `--json`, `--quiet`). See [`opencode/README.md`](opencode/README.md) for the full agent table, vault probing order, rollback steps, and platform details.

### Linux/

| File | Description |
|------|-------------|
| `.bashrc` | Bash initialization — sets PATH, large shared history (`histappend`, `ignoreboth`), sources `.aliases`, sets prompt |

### MacOS/

| File | Description |
|------|-------------|
| `.zshrc` | Zsh initialization — sets PATH (user dirs for non-root only), large history shared between terminals, sources `.aliases`, sets prompt (red for root, green for user), loads nvm from `~/.nvm` if present (guarded, so it is a no-op where nvm is not installed; loaded last so `nvm use` wins over any Homebrew `node`) |
| `macos-fix-home-end.sh` | Remaps Home/End keys to beginning/end of line via DefaultKeyBinding.dict |

### Windows/

| File | Description |
|------|-------------|
| `setup.bat` | Bootstrap a new Windows machine — installs the baseline tools (Git, GitHub CLI, less) via winget (1.7+); idempotent |
| `deploy.ps1` | Windows deployment implementation (invoked by the root `deploy.bat` wrapper; compatible with Windows PowerShell 5.1 and PowerShell 7) |
| `Microsoft.PowerShell_profile.ps1` | PowerShell profile — equivalents of the shared aliases (`e`, `m`, `z`, `hex`, `lsd`, `rmbak`, `ipa`), colored user@host:dir prompt (red for admin, green otherwise), and the upstream-commit check |
| `aliases.bat` | DOS aliases: `ls`, `cp`, `xcp`, `mv`, `clear`, `h`, `alias` |
| `netlogon.bat` | Network logon script |
| `run-bi.bat` | BI application launcher |
| `MJS - fix passwordless login.bat` | Passwordless login fix script |
| `hitman2-keys.reg` | Game-specific key bindings registry file |

### Windows/right-click/

Registry files to enable or disable the Windows context menu:

- `enable_right_click_Allusers.reg` / `disable_right_click_Allusers.reg`
- `enable_right_click_Currentuser.reg` / `disable_right_click_Currentuser.reg`

### tests/

| File | Description |
|------|-------------|
| `verify_config_smoke.py` | Cross-platform smoke test for the `verify-config` skill's script, run by CI on Linux, macOS, and Windows. Installs a stub `opencode` CLI (a `.cmd` shim on Windows, the case that used to fail) and asserts the script resolves it, renders the report, parses `--json`, honours `--quiet` and the `0`/`1`/`2` exit codes, and fails with exit 2 and no traceback when no CLI exists. Needs no service, network, or login — run it directly with `python tests/verify_config_smoke.py` |

### Deploy Scripts

| File | Description |
|------|-------------|
| `deploy.sh` | Deploys config files on Linux/macOS (and Git Bash on Windows, where it installs `.bashrc` too) — installs the Claude status line script and merges `claude-prompt.json` into `~/.claude/settings.json` (both only when Claude Code is installed), installs `antigravity/GEMINI.md` and `antigravity/mcp_config.json` to `~/.gemini/config/` when Antigravity is installed, installs `zed/settings.json` to `~/.config/zed/settings.json` (`%APPDATA%\Zed\settings.json` on Git Bash) when Zed is installed, installs the OpenCode config with its AI-memory glob filled in plus the `verify-config` skill (symlinking `verify-config` into `~/.opencode/bin` when present), and on macOS disables grammar checking and automatic spelling correction in Gemini Desktop (`com.google.GeminiMacOS`) when `Gemini.app` is installed — backs up existing files, skips unchanged, installs atomically, and exits 1 if anything failed. `--dry-run` previews. When run as root/sudo, deploys to root's home directory |
| `deploy.bat` | Thin Windows entry-point wrapper that delegates to `Windows/deploy.ps1` — deploys `.emacs`, `aliases.bat`, the Claude status line and `settings.json` merge when Claude Code is installed, `antigravity/GEMINI.md` and `antigravity/mcp_config.json` to `%USERPROFILE%\.gemini\config\` when Antigravity is installed, `zed/settings.json` to `%APPDATA%\Zed\settings.json` when Zed is installed, the OpenCode config with its AI-memory glob filled in plus the `verify-config` skill and `verify-config.cmd` shim when `~/.opencode/bin` exists, the PowerShell profile for both Windows PowerShell 5.1 and pwsh 7 if installed, and `.aliases`/`.bashrc` for Git Bash if installed — backs up existing files, skips unchanged, installs atomically, and exits 1 if anything failed. `--dry-run` previews |

## Notes

- One accepted risk is recorded rather than fixed: the vault path is substituted
  into `opencode.jsonc` as literal text and the result is installed unvalidated,
  so a `"` or `\` in the path would install a config OpenCode silently skips.
  Unreachable in normal use — see
  [Accepted risk](opencode/README.md#accepted-risk-the-render-does-not-escape-or-validate)
  for the measurements and the conditions that would reopen it.
- Line endings and encodings are enforced via `.gitattributes`:
  - Shell scripts and dotfiles use Unix line endings (LF)
  - Batch files and PowerShell scripts use DOS line endings (CRLF)
  - Registry files use UTF-16 encoding with BOM
- CI (GitHub Actions) runs shellcheck, bash/zsh syntax and source checks, JSON/JSONC and `.reg` encoding checks, a status line render test, `deploy.sh` behavior tests (smoke tests on Linux and macOS covering the Darwin-only branches, dry run, symlinked and unwritable destinations, preserved file modes, the read-only-but-unchanged edge, invalid snippet, `&` in `OBSIDIAN_VAULT`, sourcing from bash and zsh), `deploy.bat` smoke tests on Windows, PSScriptAnalyzer, and the `verify-config` smoke test (including `--dir` standalone mode and unknown flags) on Linux, macOS, and Windows on every push. The macOS job also sources `.zshrc` with a stubbed `~/.nvm` to prove the nvm block loads when present and is a clean no-op (status 0) when absent, and verifies Gemini Desktop defaults (`SKIP` when absent, `--dry-run`, `SET`, and `UNCHANGED`)

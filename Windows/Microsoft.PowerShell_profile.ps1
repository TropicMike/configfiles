# PowerShell equivalents of the shared .aliases, plus the same colored prompt
# as the bash/zsh configs. Deployed by deploy.bat to $PROFILE.CurrentUserCurrentHost
# for both Windows PowerShell 5.1 and PowerShell 7 (pwsh), so keep everything
# 5.1-compatible (no ternary, no && / || pipeline chains).

# Editor: GUI Emacs (runemacs, doesn't block the console) -> console emacs ->
# notepad fallback. EDITOR is set for tools like git; `e` is the shortcut.
if (Get-Command runemacs -ErrorAction SilentlyContinue) {
    $env:EDITOR = 'runemacs'
    Set-Alias -Name e -Value runemacs
} elseif (Get-Command emacs -ErrorAction SilentlyContinue) {
    $env:EDITOR = 'emacs'
    Set-Alias -Name e -Value emacs
} else {
    $env:EDITOR = 'notepad'
    Set-Alias -Name e -Value notepad
}

# Claude Code mouse click handling: '0' (set here) keeps it enabled; set to
# '1' to disable it so terminal-native click behavior (text selection, etc.)
# keeps working.
$env:CLAUDE_CODE_DISABLE_MOUSE_CLICKS = '0'

# Command shortcuts mirroring .aliases. md/mkdir, h (history), cp, mv, and ls
# already exist as PowerShell built-in aliases, so only the gaps are filled.
Set-Alias -Name z -Value Clear-Host
Set-Alias -Name hex -Value Format-Hex

# Pager: prefer less (winget jftuga.less or Git for Windows); fall back to more.
# less options: -X leave output on screen after quitting, -i case-insensitive
# search (mirrors the LESS export in .aliases).
if (Get-Command less -ErrorAction SilentlyContinue) {
    Set-Alias -Name m -Value less
    $env:LESS = '-Xi'
} else {
    Set-Alias -Name m -Value more
}

# Long listing including hidden files, newest first, paged (like `ls -lath | less`).
# Pipes through `m` so it uses the best pager found above. Arguments (e.g. a
# path) are passed on to Get-ChildItem.
function lsd { Get-ChildItem -Force @args | Sort-Object LastWriteTime -Descending | m }

# Delete Emacs backup (*~) and autosave (#*#) files in the current directory.
function rmbak { Remove-Item -Path '*~', '#*#' -ErrorAction SilentlyContinue }

# Print each interface and its IPv4 address.
function ipa {
    Get-NetIPAddress -AddressFamily IPv4 |
        Sort-Object -Property InterfaceAlias |
        Format-Table -Property InterfaceAlias, IPAddress -AutoSize
}

# Prompt: user@host:dir>  -- username red when elevated / green otherwise
# (visual warning that you're admin), hostname yellow, dir blue; matches the
# bash/zsh prompts. Also sets the window title to the hostname each prompt.
# Elevation can't change within a session, so it's checked once here rather
# than on every prompt.
$script:promptUserColor = if (([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)) { 'Red' } else { 'Green' }
function prompt {
    $Host.UI.RawUI.WindowTitle = $env:COMPUTERNAME
    Write-Host "$env:USERNAME@" -NoNewline -ForegroundColor $script:promptUserColor
    Write-Host $env:COMPUTERNAME -NoNewline -ForegroundColor Yellow
    Write-Host ':' -NoNewline
    $loc = (Get-Location).Path
    if ($loc -eq $HOME) {
        $dir = '~'
    } else {
        $dir = Split-Path -Path $loc -Leaf
        if (-not $dir) { $dir = $loc }
    }
    Write-Host $dir -NoNewline -ForegroundColor Blue
    return '> '
}

# Check whether the configfiles repo has new upstream commits and print a
# pull + deploy reminder (mirrors the check in .aliases). To avoid delaying
# shell startup with a network round-trip, compare against the refs from the
# LAST fetch (instant), then kick off a detached background fetch (only when
# FETCH_HEAD is missing or >60m old) so the next shell sees fresh refs. Like
# .aliases, the fetch is retried with backoff (3 attempts, 30s apart) because
# the network may not be up yet right after sleep/wake. No-op on machines
# without the repo cloned.
$cfgRepo = Join-Path $HOME 'Repos\configfiles'
if (-not (Test-Path (Join-Path $cfgRepo '.git'))) { $cfgRepo = 'C:\Repos\configfiles' }
if ((Test-Path (Join-Path $cfgRepo '.git')) -and (Get-Command git -ErrorAction SilentlyContinue)) {
    # Compare against the tracked upstream (@{u}), falling back to origin/HEAD
    # then origin/main if no upstream is configured. One git call in the common
    # case, since this runs synchronously at startup.
    $n = git -C $cfgRepo rev-list --count 'HEAD..@{u}' 2>$null
    if ($LASTEXITCODE -ne 0) { $n = git -C $cfgRepo rev-list --count HEAD..origin/HEAD 2>$null }
    if ($LASTEXITCODE -ne 0) { $n = git -C $cfgRepo rev-list --count HEAD..origin/main 2>$null }
    if ($LASTEXITCODE -eq 0 -and [int]$n -gt 0) {
        Write-Host "configfiles: $n new commit(s) upstream - run: git -C `"$cfgRepo`" pull; & `"$cfgRepo\deploy.bat`"" -ForegroundColor Yellow
    }
    # Check FETCH_HEAD freshness here before spawning a background PowerShell so
    # terminals opened within the 60-minute window pay zero process-launch cost.
    $fetchHead = Join-Path $cfgRepo '.git\FETCH_HEAD'
    $needsFetch = (-not (Test-Path -LiteralPath $fetchHead)) -or
                  ((Get-Item -LiteralPath $fetchHead).LastWriteTime -lt (Get-Date).AddMinutes(-60))
    if ($needsFetch) {
        # The retry loop runs in a hidden child PowerShell of the same edition.
        # It's passed via -EncodedCommand (base64, no spaces) because
        # Start-Process joins -ArgumentList with spaces without quoting, which
        # would split a repo path like C:\Users\First Last\Repos\configfiles.
        $repoLiteral = "'" + ($cfgRepo -replace "'", "''") + "'"
        $fetch = "`$env:GIT_TERMINAL_PROMPT = '0'; for (`$i = 3; `$i -gt 0; `$i--) { git -C $repoLiteral fetch -q 2>`$null; if (`$LASTEXITCODE -eq 0) { break }; if (`$i -gt 1) { Start-Sleep -Seconds 30 } }"
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($fetch))
        if ($PSVersionTable.PSEdition -eq 'Core') { $psExe = Join-Path $PSHOME 'pwsh.exe' } else { $psExe = Join-Path $PSHOME 'powershell.exe' }
        Start-Process -FilePath $psExe -ArgumentList '-NoProfile', '-NonInteractive', '-EncodedCommand', $encoded -WindowStyle Hidden
    }
}
Remove-Variable -Name cfgRepo, n, fetchHead, needsFetch, repoLiteral, fetch, encoded, psExe -ErrorAction SilentlyContinue

# Deploys shared and Windows config files from this repo into %USERPROFILE%.
# Invoked by deploy.bat at the repo root, or directly from PowerShell.
# Kept compatible with Windows PowerShell 5.1 (no ternary, no && / ||, no
# multi-arg Join-Path).

Set-StrictMode -Version Latest

$script:DryRun = $false
$script:Failed = $false
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

foreach ($arg in $args) {
    switch (([string]$arg).ToLowerInvariant()) {
        { $_ -in @('-n', '--dry-run') } { $script:DryRun = $true }
        { $_ -in @('-h', '--help') } {
            Write-Output @'
Usage: deploy.bat [-n|--dry-run] [-h|--help]

Installs the shared and Windows config files from this repo into
%USERPROFILE%, backing up any file it replaces to <file>.bak and
skipping files that are already up to date. Installs the Claude Code
status line and merges claude-prompt.json into %USERPROFILE%\.claude\settings.json
when Claude Code is installed, installs the OpenCode config and skills
if opencode is installed, installs the Antigravity global config
(%USERPROFILE%\.gemini\config\GEMINI.md and mcp_config.json) if Antigravity
is installed, and installs Zed settings (%APPDATA%\Zed\settings.json) if Zed is installed.

  -n, --dry-run  print what would be installed, backed up, or merged,
                 without writing anything
  -h, --help     show this help
'@
            exit 0
        }
        default {
            [Console]::Error.WriteLine("deploy.bat: unknown option '$arg' (see --help)")
            exit 2
        }
    }
}

function Test-FileEqual {
    param(
        [Parameter(Mandatory = $true)][string]$PathA,
        [Parameter(Mandatory = $true)][string]$PathB
    )
    $bytesA = [IO.File]::ReadAllBytes($PathA)
    $bytesB = [IO.File]::ReadAllBytes($PathB)
    if ($bytesA.Length -ne $bytesB.Length) {
        return $false
    }
    for ($i = 0; $i -lt $bytesA.Length; $i++) {
        if ($bytesA[$i] -ne $bytesB[$i]) {
            return $false
        }
    }
    return $true
}

function Copy-ConfigFile {
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Destination
    )
    if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) {
        Write-Output "  SKIP $(Split-Path -Leaf $Source) (not found)"
        return
    }
    $destExists = Test-Path -LiteralPath $Destination -PathType Leaf
    if ($destExists -and (Test-FileEqual $Source $Destination)) {
        Write-Output "  UNCHANGED $(Split-Path -Leaf $Destination)"
        return
    }
    if ($destExists -and (((Get-Item -LiteralPath $Destination).Attributes -band [IO.FileAttributes]::ReadOnly) -ne 0)) {
        Write-Output "  ERROR $Destination is not writable (fix its permissions and re-run)"
        $script:Failed = $true
        return
    }
    if ($script:DryRun) {
        if ($destExists) {
            Write-Output "  WOULD BACK UP $Destination -> $Destination.bak"
        }
        Write-Output "  WOULD INSTALL $Destination"
        return
    }
    $parentDir = Split-Path -Parent $Destination
    if ($parentDir -and -not (Test-Path -LiteralPath $parentDir -PathType Container)) {
        try {
            New-Item -ItemType Directory -Path $parentDir -Force -ErrorAction Stop | Out-Null
        } catch {
            Write-Output "  ERROR creating parent directory for $Destination"
            $script:Failed = $true
            return
        }
    }
    if ($destExists) {
        try {
            Copy-Item -LiteralPath $Destination -Destination "$Destination.bak" -Force -ErrorAction Stop
            Write-Output "  BACKUP $Destination -> $Destination.bak"
        } catch {
            Write-Output "  ERROR backing up $Destination (leaving it untouched)"
            $script:Failed = $true
            return
        }
    }
    # Copy to a temp file next to the destination and move it into place, so a
    # failed copy (locked file, permissions, OneDrive) can never leave a
    # truncated file at the destination.
    $tmpDest = "$Destination.tmp"
    try {
        Copy-Item -LiteralPath $Source -Destination $tmpDest -Force -ErrorAction Stop
    } catch {
        if (Test-Path -LiteralPath $tmpDest) {
            Remove-Item -LiteralPath $tmpDest -Force -ErrorAction SilentlyContinue
        }
        Write-Output "  ERROR copying $Source -> $Destination"
        $script:Failed = $true
        return
    }
    try {
        Move-Item -LiteralPath $tmpDest -Destination $Destination -Force -ErrorAction Stop
    } catch {
        if (Test-Path -LiteralPath $tmpDest) {
            Remove-Item -LiteralPath $tmpDest -Force -ErrorAction SilentlyContinue
        }
        Write-Output "  ERROR installing $Destination"
        $script:Failed = $true
        return
    }
    Write-Output "  INSTALLED $Destination"
}

function Merge-JsonObject {
    param($Base, $Overlay)
    $result = [ordered]@{}
    foreach ($p in $Base.PSObject.Properties) {
        $result[$p.Name] = $p.Value
    }
    foreach ($p in $Overlay.PSObject.Properties) {
        if ($result.Contains($p.Name) -and
            $result[$p.Name] -is [PSCustomObject] -and
            $p.Value -is [PSCustomObject]) {
            $result[$p.Name] = Merge-JsonObject $result[$p.Name] $p.Value
        } else {
            $result[$p.Name] = $p.Value
        }
    }
    return [PSCustomObject]$result
}

# Deep-merge a JSON snippet into an existing JSON file (snippet keys win),
# leaving the destination's other settings intact.
function Merge-JsonFile {
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Destination
    )
    if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) {
        Write-Output "  SKIP $(Split-Path -Leaf $Source) (not found)"
        return
    }
    try {
        $srcRaw = [IO.File]::ReadAllText($Source, $script:Utf8NoBom)
        $srcObj = ConvertFrom-Json $srcRaw
        if ($null -eq $srcObj) {
            throw 'empty JSON'
        }
    } catch {
        Write-Output "  SKIP $(Split-Path -Leaf $Source) (not valid JSON)"
        return
    }

    $destExists = Test-Path -LiteralPath $Destination -PathType Leaf
    if ($destExists) {
        try {
            $destRaw = [IO.File]::ReadAllText($Destination, $script:Utf8NoBom)
            $destObj = ConvertFrom-Json $destRaw
            if ($null -eq $destObj) {
                throw 'empty JSON'
            }
        } catch {
            Write-Output "  SKIP $Destination (existing file is not valid JSON)"
            return
        }
        $merged = Merge-JsonObject $destObj $srcObj
    } else {
        $merged = $srcObj
    }

    $tmpMerged = Join-Path ([IO.Path]::GetTempPath()) ("merge-json-" + [IO.Path]::GetRandomFileName() + ".json")
    try {
        $json = ($merged | ConvertTo-Json -Depth 20) + [Environment]::NewLine
        [IO.File]::WriteAllText($tmpMerged, $json, $script:Utf8NoBom)

        if ($destExists -and (Test-FileEqual $tmpMerged $Destination)) {
            Write-Output "  UNCHANGED $(Split-Path -Leaf $Destination)"
            return
        }
        if ($destExists -and (((Get-Item -LiteralPath $Destination).Attributes -band [IO.FileAttributes]::ReadOnly) -ne 0)) {
            Write-Output "  ERROR $Destination is not writable (fix its permissions and re-run)"
            $script:Failed = $true
            return
        }
        if ($script:DryRun) {
            if ($destExists) {
                Write-Output "  WOULD BACK UP $Destination -> $Destination.bak"
                Write-Output "  WOULD MERGE $Source -> $Destination"
            } else {
                Write-Output "  WOULD CREATE $Destination from $Source"
            }
            return
        }

        $parentDir = Split-Path -Parent $Destination
        if ($parentDir -and -not (Test-Path -LiteralPath $parentDir -PathType Container)) {
            New-Item -ItemType Directory -Path $parentDir -Force -ErrorAction Stop | Out-Null
        }
        if ($destExists) {
            try {
                Copy-Item -LiteralPath $Destination -Destination "$Destination.bak" -Force -ErrorAction Stop
                Write-Output "  BACKUP $Destination -> $Destination.bak"
            } catch {
                Write-Output "  ERROR backing up $Destination (leaving it untouched)"
                $script:Failed = $true
                return
            }
        }
        $tmpDest = "$Destination.tmp"
        try {
            Copy-Item -LiteralPath $tmpMerged -Destination $tmpDest -Force -ErrorAction Stop
            Move-Item -LiteralPath $tmpDest -Destination $Destination -Force -ErrorAction Stop
            Write-Output "  MERGED $Source -> $Destination"
        } catch {
            if (Test-Path -LiteralPath $tmpDest) {
                Remove-Item -LiteralPath $tmpDest -Force -ErrorAction SilentlyContinue
            }
            Write-Output "  ERROR installing $Destination"
            $script:Failed = $true
        }
    } catch {
        Write-Output "  ERROR merging $Source -> $Destination"
        $script:Failed = $true
    } finally {
        if (Test-Path -LiteralPath $tmpMerged) {
            Remove-Item -LiteralPath $tmpMerged -Force -ErrorAction SilentlyContinue
        }
    }
}

# On Windows, spawning bare `npx` (a .cmd shim) from GUI hosts like Antigravity
# can fail with ENOENT or flash console windows. Rewrite `"command": "npx"`
# entries to invoke node.exe + npx-cli.js directly when both are found, keeping
# antigravity/mcp_config.json portable for Linux and macOS.
function Install-AntigravityMcpConfig {
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Destination
    )
    if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) {
        Write-Output "  SKIP $(Split-Path -Leaf $Source) (not found)"
        return
    }
    $nodeCmd = Get-Command node -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    $nodeExe = $null
    $npxCli = $null
    if ($nodeCmd) {
        $candidateCli = Join-Path (Split-Path -Parent $nodeCmd.Source) 'node_modules\npm\bin\npx-cli.js'
        if (Test-Path -LiteralPath $candidateCli -PathType Leaf) {
            $nodeExe = $nodeCmd.Source
            $npxCli = $candidateCli
        }
    }
    if (-not $nodeExe) {
        Copy-ConfigFile $Source $Destination
        return
    }
    $tmpRendered = Join-Path ([IO.Path]::GetTempPath()) ("mcp-config-rendered-" + [IO.Path]::GetRandomFileName() + ".json")
    try {
        $raw = [IO.File]::ReadAllText($Source, $script:Utf8NoBom)
        $obj = ConvertFrom-Json $raw
        $changed = $false
        if ($obj -and $obj.PSObject.Properties['mcpServers'] -and $obj.mcpServers -is [PSCustomObject]) {
            foreach ($p in $obj.mcpServers.PSObject.Properties) {
                $srv = $p.Value
                if ($srv -is [PSCustomObject] -and
                    $srv.PSObject.Properties['command'] -and
                    $srv.command -eq 'npx') {
                    $srv.command = $nodeExe
                    $existingArgs = @()
                    if ($srv.PSObject.Properties['args'] -and $null -ne $srv.args) {
                        $existingArgs = @($srv.args)
                    }
                    $newArgs = @($npxCli) + $existingArgs
                    if ($srv.PSObject.Properties['args']) {
                        $srv.args = $newArgs
                    } else {
                        $srv | Add-Member -NotePropertyName 'args' -NotePropertyValue $newArgs
                    }
                    $changed = $true
                }
            }
        }
        if (-not $changed) {
            Copy-ConfigFile $Source $Destination
            return
        }
        $json = ($obj | ConvertTo-Json -Depth 20) + "`n"
        [IO.File]::WriteAllText($tmpRendered, $json, $script:Utf8NoBom)
        Copy-ConfigFile $tmpRendered $Destination
    } catch {
        Write-Output '  ERROR rendering mcp_config.json'
        $script:Failed = $true
    } finally {
        if (Test-Path -LiteralPath $tmpRendered) {
            Remove-Item -LiteralPath $tmpRendered -Force -ErrorAction SilentlyContinue
        }
    }
}

# Render opencode.jsonc's __AI_MEMORY_GLOB__ placeholder into a temp copy, then
# install through Copy-ConfigFile so backup, unchanged-skip and atomic install
# all still apply.
function Install-OpenCodeConfig {
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Destination,
        [Parameter(Mandatory = $true)][string]$UserHome
    )
    if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) {
        Write-Output "  SKIP $(Split-Path -Leaf $Source) (not found)"
        return
    }
    $vaultDir = $null
    if ($env:OBSIDIAN_VAULT) {
        $vaultDir = $env:OBSIDIAN_VAULT.TrimEnd('\', '/')
    } else {
        $candidates = @(
            (Join-Path $UserHome 'Documents\MJS-Obsidian-Vault'),
            (Join-Path $UserHome 'Vaults\MJS-Obsidian-Vault'),
            (Join-Path $UserHome 'MJS-Obsidian-Vault'),
            $UserHome
        )
        foreach ($candidate in $candidates) {
            if (Test-Path -LiteralPath (Join-Path $candidate 'AI-memory') -PathType Container) {
                $vaultDir = $candidate
                break
            }
        }
        if (-not $vaultDir) {
            $vaultDir = Join-Path $UserHome 'Documents\MJS-Obsidian-Vault'
        }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $vaultDir 'AI-memory') -PathType Container)) {
        Write-Output "  WARNING: no AI-memory folder at `"$vaultDir`""
        Write-Output '           set OBSIDIAN_VAULT to your vault, or AI memory will not load'
    }
    # JSON needs forward slashes in the glob, not Windows backslashes.
    $aiMemoryGlob = ((Join-Path $vaultDir 'AI-memory\*.md') -replace '\\', '/')
    $tmpRendered = Join-Path ([IO.Path]::GetTempPath()) ("opencode-rendered-" + [IO.Path]::GetRandomFileName() + ".jsonc")
    try {
        $template = [IO.File]::ReadAllText($Source, $script:Utf8NoBom)
        $rendered = $template.Replace('__AI_MEMORY_GLOB__', $aiMemoryGlob)
        [IO.File]::WriteAllText($tmpRendered, $rendered, $script:Utf8NoBom)
        Copy-ConfigFile $tmpRendered $Destination
    } catch {
        Write-Output '  ERROR rendering opencode.jsonc'
        $script:Failed = $true
    } finally {
        if (Test-Path -LiteralPath $tmpRendered) {
            Remove-Item -LiteralPath $tmpRendered -Force -ErrorAction SilentlyContinue
        }
    }
}

# Skills live under opencode\skills\<id>\ in the repo and deploy recursively
# into the config dir's skills\ folder, skipping __pycache__ and *.pyc.
function Install-OpenCodeSkills {
    param(
        [Parameter(Mandatory = $true)][string]$SourceDir,
        [Parameter(Mandatory = $true)][string]$DestinationDir
    )
    if (-not (Test-Path -LiteralPath $SourceDir -PathType Container)) {
        Write-Output '  SKIP opencode skills (not found)'
        return
    }
    $srcRoot = (Get-Item -LiteralPath $SourceDir).FullName.TrimEnd('\') + '\'
    $foundAny = $false
    $files = Get-ChildItem -LiteralPath $SourceDir -Recurse -File | Sort-Object FullName
    foreach ($file in $files) {
        if ($file.Extension -ieq '.pyc') {
            continue
        }
        $rel = $file.FullName.Substring($srcRoot.Length)
        if ($rel -match '(^|\\)__pycache__\\') {
            continue
        }
        $foundAny = $true
        Copy-ConfigFile $file.FullName (Join-Path $DestinationDir $rel)
    }
    if (-not $foundAny) {
        Write-Output '  SKIP opencode skills (no files)'
    }
}

# Expose verify-config as a command in %USERPROFILE%\.opencode\bin when that
# directory exists (mirrors deploy.sh's symlink). Checks `py` before `python`
# so the Microsoft Store python.exe alias does not shadow a real py launcher.
function Install-VerifyConfigShim {
    param(
        [Parameter(Mandatory = $true)][string]$RepoDir,
        [Parameter(Mandatory = $true)][string]$OpenCodeDir,
        [Parameter(Mandatory = $true)][string]$UserHome
    )
    $vcRepoSrc = Join-Path $RepoDir 'opencode\skills\verify-config\scripts\verify_config.py'
    $vcSrc = Join-Path $OpenCodeDir 'skills\verify-config\scripts\verify_config.py'
    $vcBinDir = Join-Path $UserHome '.opencode\bin'
    $vcShim = Join-Path $vcBinDir 'verify-config.cmd'
    if (-not (Test-Path -LiteralPath $vcBinDir -PathType Container)) {
        return
    }
    if (-not (Test-Path -LiteralPath $vcRepoSrc -PathType Leaf)) {
        return
    }
    $lines = @(
        '@echo off',
        'where py >nul 2>&1',
        'if errorlevel 1 goto :use_python',
        "py -3 `"$vcSrc`" %*",
        'goto :eof',
        ':use_python',
        "python `"$vcSrc`" %*"
    )
    $shimContent = ($lines -join "`r`n") + "`r`n"
    $tmpShim = Join-Path ([IO.Path]::GetTempPath()) ("verify-config-" + [IO.Path]::GetRandomFileName() + ".cmd")
    try {
        [IO.File]::WriteAllText($tmpShim, $shimContent, $script:Utf8NoBom)
        if ((Test-Path -LiteralPath $vcShim -PathType Leaf) -and (Test-FileEqual $tmpShim $vcShim)) {
            Write-Output '  UNCHANGED verify-config.cmd'
            return
        }
        if ($script:DryRun) {
            Write-Output "  WOULD INSTALL $vcShim"
            return
        }
        $tmpDest = "$vcShim.tmp"
        try {
            Copy-Item -LiteralPath $tmpShim -Destination $tmpDest -Force -ErrorAction Stop
            Move-Item -LiteralPath $tmpDest -Destination $vcShim -Force -ErrorAction Stop
            Write-Output "  INSTALLED $vcShim"
        } catch {
            if (Test-Path -LiteralPath $tmpDest) {
                Remove-Item -LiteralPath $tmpDest -Force -ErrorAction SilentlyContinue
            }
            Write-Output "  ERROR installing $vcShim"
            $script:Failed = $true
        }
    } finally {
        if (Test-Path -LiteralPath $tmpShim) {
            Remove-Item -LiteralPath $tmpShim -Force -ErrorAction SilentlyContinue
        }
    }
}

$repoDir = Split-Path -Parent $PSScriptRoot
$userHome = $env:USERPROFILE

if ($script:DryRun) {
    Write-Output "Dry run: showing what would be deployed to $userHome (nothing is written)"
} else {
    Write-Output "Deploying config files to $userHome"
}
Write-Output ''

Copy-ConfigFile (Join-Path $repoDir '.emacs') (Join-Path $userHome '.emacs')
Copy-ConfigFile (Join-Path $repoDir 'Windows\aliases.bat') (Join-Path $userHome 'aliases.bat')

# Claude Code's status line: deploy the script and merge the snippet only when
# Claude Code is present -- either its binary is on PATH, or ~/.claude already
# exists (which also keeps updating an install whose binary isn't on PATH yet).
if ((Get-Command claude -ErrorAction SilentlyContinue) -or
    (Test-Path -LiteralPath (Join-Path $userHome '.claude') -PathType Container)) {
    Copy-ConfigFile (Join-Path $repoDir 'claude-statusline.sh') (Join-Path $userHome '.claude\statusline.sh')
    Merge-JsonFile (Join-Path $repoDir 'claude-prompt.json') (Join-Path $userHome '.claude\settings.json')
} else {
    Write-Output '  SKIP claude-prompt.json (claude not installed)'
}

# Antigravity global rules and MCP servers: deploy when Antigravity CLI (`agy`)
# is on PATH or ~/.gemini already exists (e.g. desktop app / IDE install).
if ((Get-Command agy -ErrorAction SilentlyContinue) -or
    (Test-Path -LiteralPath (Join-Path $userHome '.gemini') -PathType Container)) {
    Copy-ConfigFile (Join-Path $repoDir 'antigravity\GEMINI.md') (Join-Path $userHome '.gemini\config\GEMINI.md')
    Install-AntigravityMcpConfig (Join-Path $repoDir 'antigravity\mcp_config.json') (Join-Path $userHome '.gemini\config\mcp_config.json')
} else {
    Write-Output '  SKIP GEMINI.md (antigravity not installed)'
    Write-Output '  SKIP mcp_config.json (antigravity not installed)'
}

# Zed reads its settings from %APPDATA%\Zed\settings.json on Windows.
if ($env:APPDATA) {
    $zedDir = Join-Path $env:APPDATA 'Zed'
} else {
    $zedDir = Join-Path $userHome 'AppData\Roaming\Zed'
}
$hasZed = $false
if ((Get-Command zed -ErrorAction SilentlyContinue) -or
    (Test-Path -LiteralPath $zedDir -PathType Container)) {
    $hasZed = $true
} elseif ($env:LocalAppData -and
          (Test-Path -LiteralPath (Join-Path $env:LocalAppData 'Programs\Zed\Zed.exe') -PathType Leaf)) {
    $hasZed = $true
}
if ($hasZed) {
    Copy-ConfigFile (Join-Path $repoDir 'zed\settings.json') (Join-Path $zedDir 'settings.json')
} else {
    Write-Output '  SKIP zed/settings.json (zed not installed)'
}

# OpenCode reads its global config from %XDG_CONFIG_HOME%\opencode, falling
# back to %USERPROFILE%\.config\opencode.
if ($env:XDG_CONFIG_HOME) {
    $openCodeDir = Join-Path $env:XDG_CONFIG_HOME 'opencode'
} else {
    $openCodeDir = Join-Path $userHome '.config\opencode'
}
if ((Get-Command opencode -ErrorAction SilentlyContinue) -or
    (Test-Path -LiteralPath (Join-Path $userHome '.opencode\bin\opencode.exe') -PathType Leaf)) {
    Install-OpenCodeConfig (Join-Path $repoDir 'opencode\opencode.jsonc') (Join-Path $openCodeDir 'opencode.jsonc') $userHome
    Install-OpenCodeSkills (Join-Path $repoDir 'opencode\skills') (Join-Path $openCodeDir 'skills')
    Install-VerifyConfigShim $repoDir $openCodeDir $userHome
} else {
    Write-Output '  SKIP opencode.jsonc (opencode not installed)'
    Write-Output '  SKIP opencode skills (opencode not installed)'
}

# PowerShell profile: ask each installed PowerShell where its per-user,
# per-host profile lives (the path differs between Windows PowerShell 5.1
# and pwsh 7, and may be OneDrive-redirected), then install there.
$psProfiles = @()
if ($PROFILE -and $PROFILE.PSObject.Properties['CurrentUserCurrentHost'] -and $PROFILE.CurrentUserCurrentHost) {
    $psProfiles += $PROFILE.CurrentUserCurrentHost
}
$otherPs = if ($PSVersionTable.PSEdition -eq 'Core') { 'powershell' } else { 'pwsh' }
if (Get-Command $otherPs -ErrorAction SilentlyContinue) {
    $otherProfile = (& $otherPs -NoProfile -Command '$PROFILE.CurrentUserCurrentHost' 2>$null) | Select-Object -Last 1
    if ($otherProfile) {
        $psProfiles += ([string]$otherProfile).Trim()
    }
}
foreach ($profilePath in ($psProfiles | Select-Object -Unique)) {
    Copy-ConfigFile (Join-Path $repoDir 'Windows\Microsoft.PowerShell_profile.ps1') $profilePath
}

# Git Bash (if installed) sources ~/.bashrc like Linux and can use the
# shared .aliases, so deploy both.
$hasGitBash = $false
if ($env:ProgramFiles -and (Test-Path -LiteralPath (Join-Path $env:ProgramFiles 'Git\bin\bash.exe') -PathType Leaf)) {
    $hasGitBash = $true
} elseif ($env:LocalAppData -and (Test-Path -LiteralPath (Join-Path $env:LocalAppData 'Programs\Git\bin\bash.exe') -PathType Leaf)) {
    $hasGitBash = $true
}
if ($hasGitBash) {
    Copy-ConfigFile (Join-Path $repoDir '.aliases') (Join-Path $userHome '.aliases')
    Copy-ConfigFile (Join-Path $repoDir 'Linux\.bashrc') (Join-Path $userHome '.bashrc')
}

Write-Output ''
if ($script:Failed) {
    Write-Output 'Done, with errors (see the ERROR lines above).'
    exit 1
}
if ($script:DryRun) {
    Write-Output 'Dry run complete; nothing was changed.'
    exit 0
}
Write-Output 'Done.'
exit 0

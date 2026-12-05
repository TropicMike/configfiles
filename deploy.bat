@echo off
setlocal
set SCRIPT_DIR=%~dp0
rem Set to 1 by :backup_and_copy / :merge_json on any failure; makes the script exit 1.
set FAILED=0
set DRY_RUN=0

:parse_args
if "%~1"=="" goto :args_done
if /i "%~1"=="-n" goto :set_dry_run
if /i "%~1"=="--dry-run" goto :set_dry_run
if /i "%~1"=="-h" goto :show_help
if /i "%~1"=="--help" goto :show_help
echo deploy.bat: unknown option '%~1' ^(see --help^) >&2
exit /b 2

:set_dry_run
set DRY_RUN=1
shift
goto :parse_args

:show_help
echo Usage: deploy.bat [-n^|--dry-run] [-h^|--help]
echo.
echo Installs the shared and Windows config files from this repo into
echo %%USERPROFILE%%, backing up any file it replaces to ^<file^>.bak and
echo skipping files that are already up to date. Installs the Claude Code
echo status line and merges claude-prompt.json into %%USERPROFILE%%\.claude\settings.json
echo when Claude Code is installed, and installs the OpenCode config and skills
echo if opencode is installed.
echo.
echo   -n, --dry-run  print what would be installed, backed up, or merged,
echo                  without writing anything
echo   -h, --help     show this help
exit /b 0

:args_done
if "%DRY_RUN%"=="1" (
    echo Dry run: showing what would be deployed to %USERPROFILE% ^(nothing is written^)
) else (
    echo Deploying config files to %USERPROFILE%
)
echo.

call :backup_and_copy "%SCRIPT_DIR%.emacs" "%USERPROFILE%\.emacs"
call :backup_and_copy "%SCRIPT_DIR%Windows\aliases.bat" "%USERPROFILE%\aliases.bat"

rem Claude Code's status line: deploy the script and merge the snippet only when
rem Claude Code is present -- either its binary is on PATH, or ~/.claude already
rem exists (which also keeps updating an install whose binary isn't on PATH yet).
where claude >nul 2>&1
if not errorlevel 1 goto :have_claude
if exist "%USERPROFILE%\.claude" goto :have_claude
echo   SKIP claude-prompt.json ^(claude not installed^)
goto :end_claude
:have_claude
call :backup_and_copy "%SCRIPT_DIR%claude-statusline.sh" "%USERPROFILE%\.claude\statusline.sh"
call :merge_json "%SCRIPT_DIR%claude-prompt.json" "%USERPROFILE%\.claude\settings.json"
:end_claude

rem OpenCode reads its global config from %XDG_CONFIG_HOME%\opencode, falling
rem back to %USERPROFILE%\.config\opencode.
if defined XDG_CONFIG_HOME (set "OPENCODE_DIR=%XDG_CONFIG_HOME%\opencode") else (set "OPENCODE_DIR=%USERPROFILE%\.config\opencode")
rem Only deploy if OpenCode is installed: on PATH, or in its installer's
rem default location.
where opencode >nul 2>&1
if not errorlevel 1 goto :have_opencode
if exist "%USERPROFILE%\.opencode\bin\opencode.exe" goto :have_opencode
echo   SKIP opencode.jsonc ^(opencode not installed^)
echo   SKIP opencode skills ^(opencode not installed^)
goto :end_opencode
:have_opencode
if "%DRY_RUN%"=="0" if not exist "%OPENCODE_DIR%" mkdir "%OPENCODE_DIR%"
rem The Obsidian vault (and the AI-memory notes OpenCode loads from it) lives
rem outside this repo, so opencode.jsonc holds a placeholder for its glob.
rem Fill in this machine's path; OBSIDIAN_VAULT overrides the search below,
rem which mirrors deploy.sh: MJS-Obsidian-Vault under Documents, Vaults or the
rem home directory, then the home directory itself (a vault opened at ~).
rem First one holding an AI-memory folder wins.
if defined OBSIDIAN_VAULT (set "VAULT_DIR=%OBSIDIAN_VAULT%") else (set "VAULT_DIR=")
for %%v in (
  "%USERPROFILE%\Documents\MJS-Obsidian-Vault"
  "%USERPROFILE%\Vaults\MJS-Obsidian-Vault"
  "%USERPROFILE%\MJS-Obsidian-Vault"
  "%USERPROFILE%"
) do if not defined VAULT_DIR if exist "%%~v\AI-memory" set "VAULT_DIR=%%~v"
if not defined VAULT_DIR set "VAULT_DIR=%USERPROFILE%\Documents\MJS-Obsidian-Vault"
if exist "%VAULT_DIR%\AI-memory" goto :have_ai_memory
echo   WARNING: no AI-memory folder at "%VAULT_DIR%"
echo            set OBSIDIAN_VAULT to your vault, or AI memory will not load
:have_ai_memory
rem JSON needs forward slashes in the glob, not Windows backslashes.
set "AI_MEMORY_GLOB=%VAULT_DIR%\AI-memory\*.md"
set "AI_MEMORY_GLOB=%AI_MEMORY_GLOB:\=/%"
rem Render the placeholder into a temp copy, then install that through
rem :backup_and_copy so backup, unchanged-skip and atomic install still apply.
set "OPENCODE_SRC=%SCRIPT_DIR%opencode\opencode.jsonc"
set "OPENCODE_TMP=%TEMP%\opencode-rendered-%RANDOM%.jsonc"
powershell -NoProfile -Command "$u = New-Object Text.UTF8Encoding($false); $t = [IO.File]::ReadAllText($env:OPENCODE_SRC, $u); [IO.File]::WriteAllText($env:OPENCODE_TMP, $t.Replace('__AI_MEMORY_GLOB__', $env:AI_MEMORY_GLOB), $u)"
if errorlevel 1 goto :render_failed
call :backup_and_copy "%OPENCODE_TMP%" "%OPENCODE_DIR%\opencode.jsonc"
if exist "%OPENCODE_TMP%" del "%OPENCODE_TMP%" >nul 2>&1
call :install_opencode_skills
call :install_verify_config_shim
goto :end_opencode
:render_failed
if exist "%OPENCODE_TMP%" del "%OPENCODE_TMP%" >nul 2>&1
echo   ERROR rendering opencode.jsonc
set FAILED=1
:end_opencode

rem PowerShell profile: ask each installed PowerShell where its per-user,
rem per-host profile lives (the path differs between Windows PowerShell 5.1
rem and pwsh 7, and may be OneDrive-redirected), then install there.
for /f "usebackq delims=" %%p in (`powershell -NoProfile -Command "$PROFILE.CurrentUserCurrentHost"`) do call :deploy_ps_profile "%%p"
where pwsh >nul 2>&1
if not errorlevel 1 for /f "usebackq delims=" %%p in (`pwsh -NoProfile -Command "$PROFILE.CurrentUserCurrentHost"`) do call :deploy_ps_profile "%%p"

rem Git Bash (if installed) sources ~/.bashrc like Linux and can use the
rem shared .aliases, so deploy both.
if exist "%ProgramFiles%\Git\bin\bash.exe" goto :have_gitbash
if exist "%LocalAppData%\Programs\Git\bin\bash.exe" goto :have_gitbash
goto :end_gitbash
:have_gitbash
call :backup_and_copy "%SCRIPT_DIR%.aliases" "%USERPROFILE%\.aliases"
call :backup_and_copy "%SCRIPT_DIR%Linux\.bashrc" "%USERPROFILE%\.bashrc"
:end_gitbash

echo.
if "%FAILED%"=="1" (
    echo Done, with errors ^(see the ERROR lines above^).
    exit /b 1
)
if "%DRY_RUN%"=="1" (
    echo Dry run complete; nothing was changed.
    goto :eof
)
echo Done.
goto :eof

:deploy_ps_profile
call :backup_and_copy "%SCRIPT_DIR%Windows\Microsoft.PowerShell_profile.ps1" "%~1"
goto :eof

rem Skills live under opencode\skills\<id>\ in the repo and deploy recursively
rem into the config dir's skills\ folder, skipping __pycache__ and *.pyc.
:install_opencode_skills
if exist "%SCRIPT_DIR%opencode\skills" goto :skills_found
echo   SKIP opencode skills ^(not found^)
goto :eof
:skills_found
set "skills_found_any=0"
for /d %%s in ("%SCRIPT_DIR%opencode\skills\*") do call :install_one_skill "%%~fs"
if "%skills_found_any%"=="0" echo   SKIP opencode skills ^(no files^)
goto :eof

:install_one_skill
set "src_root=%~1"
set "dest_root=%OPENCODE_DIR%\skills\%~nx1"
for /r "%src_root%" %%f in (*) do call :install_skill_file "%%~ff" "%%~xf"
goto :eof

:install_skill_file
set "skill_full=%~1"
if /i "%~2"==".pyc" goto :eof
if not "%skill_full:\__pycache__\=%"=="%skill_full%" goto :eof
set "skills_found_any=1"
call set "skill_rel=%%skill_full:%src_root%\=%%"
call :backup_and_copy "%skill_full%" "%dest_root%\%skill_rel%"
goto :eof

rem Expose verify-config as a command in %USERPROFILE%\.opencode\bin when that
rem directory exists (mirrors deploy.sh's symlink).
:install_verify_config_shim
set "vc_repo_src=%SCRIPT_DIR%opencode\skills\verify-config\scripts\verify_config.py"
set "vc_src=%OPENCODE_DIR%\skills\verify-config\scripts\verify_config.py"
set "vc_bindir=%USERPROFILE%\.opencode\bin"
set "vc_shim=%vc_bindir%\verify-config.cmd"
if not exist "%vc_bindir%" goto :eof
if not exist "%vc_repo_src%" goto :eof
set "vc_tmp=%TEMP%\verify-config-%RANDOM%.cmd"
> "%vc_tmp%" echo @echo off
>> "%vc_tmp%" echo where python ^>nul 2^>^&1
>> "%vc_tmp%" echo if errorlevel 1 goto :use_py
>> "%vc_tmp%" echo python "%vc_src%" %%*
>> "%vc_tmp%" echo goto :eof
>> "%vc_tmp%" echo :use_py
>> "%vc_tmp%" echo py -3 "%vc_src%" %%*
if not exist "%vc_shim%" goto :shim_install
fc /b "%vc_tmp%" "%vc_shim%" >nul 2>&1
if errorlevel 1 goto :shim_install
del "%vc_tmp%" >nul 2>&1
goto :eof
:shim_install
if "%DRY_RUN%"=="1" goto :shim_dry_run
copy /y "%vc_tmp%" "%vc_shim%.tmp" >nul
if errorlevel 1 goto :shim_failed
move /y "%vc_shim%.tmp" "%vc_shim%" >nul
if errorlevel 1 goto :shim_failed
echo   INSTALLED %vc_shim%
del "%vc_tmp%" >nul 2>&1
goto :eof
:shim_dry_run
echo   WOULD INSTALL %vc_shim%
del "%vc_tmp%" >nul 2>&1
goto :eof
:shim_failed
if exist "%vc_shim%.tmp" del "%vc_shim%.tmp" >nul 2>&1
if exist "%vc_tmp%" del "%vc_tmp%" >nul 2>&1
echo   ERROR installing %vc_shim%
set FAILED=1
goto :eof

rem Deep-merge a JSON snippet into an existing JSON file (snippet keys win),
rem leaving the destination's other settings intact. Uses PowerShell so no
rem external jq binary is required on Windows.
:merge_json
set "msrc=%~1"
set "mdest=%~2"
if not exist "%msrc%" (
    echo   SKIP %~nx1 ^(not found^)
    goto :eof
)
set "MERGE_TMP=%TEMP%\merge-json-%RANDOM%.json"
set "MERGE_SRC=%msrc%"
set "MERGE_DEST=%mdest%"
powershell -NoProfile -Command "$u = New-Object Text.UTF8Encoding($false); function Merge-Obj($a, $b) { $o = [ordered]@{}; foreach ($p in $a.PSObject.Properties) { $o[$p.Name] = $p.Value }; foreach ($p in $b.PSObject.Properties) { if ($o.Contains($p.Name) -and $o[$p.Name] -is [PSCustomObject] -and $p.Value -is [PSCustomObject]) { $o[$p.Name] = Merge-Obj $o[$p.Name] $p.Value } else { $o[$p.Name] = $p.Value } }; [PSCustomObject]$o }; try { $sRaw = [IO.File]::ReadAllText($env:MERGE_SRC, $u); $s = ConvertFrom-Json $sRaw; if ($null -eq $s) { exit 10 } } catch { exit 10 }; if (Test-Path -LiteralPath $env:MERGE_DEST) { try { $dRaw = [IO.File]::ReadAllText($env:MERGE_DEST, $u); $d = ConvertFrom-Json $dRaw; if ($null -eq $d) { exit 11 } } catch { exit 11 }; $m = Merge-Obj $d $s } else { $m = $s }; $json = ($m | ConvertTo-Json -Depth 20) + [Environment]::NewLine; [IO.File]::WriteAllText($env:MERGE_TMP, $json, $u)"
set "merr=%errorlevel%"
if "%merr%"=="10" goto :merge_bad_src
if "%merr%"=="11" goto :merge_bad_dest
if not "%merr%"=="0" goto :merge_failed
if not exist "%mdest%" goto :merge_new
fc /b "%MERGE_TMP%" "%mdest%" >nul 2>&1
if not errorlevel 1 goto :merge_unchanged
if "%DRY_RUN%"=="1" goto :merge_dry_update
for %%d in ("%mdest%") do if not exist "%%~dpd" mkdir "%%~dpd"
copy /y "%mdest%" "%mdest%.bak" >nul
if errorlevel 1 goto :merge_backup_failed
echo   BACKUP %mdest% -^> %mdest%.bak
:merge_write
copy /y "%MERGE_TMP%" "%mdest%.tmp" >nul
if errorlevel 1 goto :merge_copy_failed
move /y "%mdest%.tmp" "%mdest%" >nul
if errorlevel 1 goto :merge_install_failed
del "%MERGE_TMP%" >nul 2>&1
echo   MERGED %msrc% -^> %mdest%
goto :eof
:merge_new
if "%DRY_RUN%"=="1" goto :merge_dry_new
for %%d in ("%mdest%") do if not exist "%%~dpd" mkdir "%%~dpd"
goto :merge_write
:merge_unchanged
del "%MERGE_TMP%" >nul 2>&1
echo   UNCHANGED %~nx2
goto :eof
:merge_dry_new
del "%MERGE_TMP%" >nul 2>&1
echo   WOULD CREATE %mdest% from %msrc%
goto :eof
:merge_dry_update
del "%MERGE_TMP%" >nul 2>&1
echo   WOULD BACK UP %mdest% -^> %mdest%.bak
echo   WOULD MERGE %msrc% -^> %mdest%
goto :eof
:merge_bad_src
if exist "%MERGE_TMP%" del "%MERGE_TMP%" >nul 2>&1
echo   SKIP %~nx1 ^(not valid JSON^)
goto :eof
:merge_bad_dest
if exist "%MERGE_TMP%" del "%MERGE_TMP%" >nul 2>&1
echo   SKIP %mdest% ^(existing file is not valid JSON^)
goto :eof
:merge_backup_failed
if exist "%MERGE_TMP%" del "%MERGE_TMP%" >nul 2>&1
echo   ERROR backing up %mdest% ^(leaving it untouched^)
set FAILED=1
goto :eof
:merge_copy_failed
if exist "%mdest%.tmp" del "%mdest%.tmp" >nul 2>&1
if exist "%MERGE_TMP%" del "%MERGE_TMP%" >nul 2>&1
echo   ERROR copying %msrc% -^> %mdest%
set FAILED=1
goto :eof
:merge_install_failed
if exist "%mdest%.tmp" del "%mdest%.tmp" >nul 2>&1
if exist "%MERGE_TMP%" del "%MERGE_TMP%" >nul 2>&1
echo   ERROR installing %mdest%
set FAILED=1
goto :eof
:merge_failed
if exist "%MERGE_TMP%" del "%MERGE_TMP%" >nul 2>&1
echo   ERROR merging %msrc% -^> %mdest%
set FAILED=1
goto :eof

:backup_and_copy
set "src=%~1"
set "dest=%~2"
if not exist "%src%" (
    echo   SKIP %~nx1 ^(not found^)
    goto :eof
)
rem The steps below use goto rather than ( ) blocks so that a path containing
rem a parenthesis (e.g. "Program Files (x86)") can't break the echo lines.
if not exist "%dest%" goto :check_dry_run
fc /b "%src%" "%dest%" >nul 2>&1
if not errorlevel 1 (
    echo   UNCHANGED %~nx2
    goto :eof
)
:check_dry_run
if "%DRY_RUN%"=="1" goto :dry_run_copy
for %%d in ("%dest%") do if not exist "%%~dpd" mkdir "%%~dpd"
for %%d in ("%dest%") do if not exist "%%~dpd" goto :mkdir_failed
if not exist "%dest%" goto :install
copy /y "%dest%" "%dest%.bak" >nul
if errorlevel 1 goto :backup_failed
echo   BACKUP %dest% -^> %dest%.bak
:install
rem Copy to a temp file next to the destination and move it into place, so a
rem failed copy (locked file, permissions, OneDrive) can never leave a
rem truncated file at the destination.
copy /y "%src%" "%dest%.tmp" >nul
if errorlevel 1 goto :copy_failed
move /y "%dest%.tmp" "%dest%" >nul
if errorlevel 1 goto :install_failed
echo   INSTALLED %dest%
goto :eof

:dry_run_copy
if exist "%dest%" echo   WOULD BACK UP %dest% -^> %dest%.bak
echo   WOULD INSTALL %dest%
goto :eof

:mkdir_failed
echo   ERROR creating parent directory for %dest%
set FAILED=1
goto :eof

:backup_failed
echo   ERROR backing up %dest% ^(leaving it untouched^)
set FAILED=1
goto :eof

:copy_failed
if exist "%dest%.tmp" del "%dest%.tmp"
echo   ERROR copying %src% -^> %dest%
set FAILED=1
goto :eof

:install_failed
if exist "%dest%.tmp" del "%dest%.tmp"
echo   ERROR installing %dest%
set FAILED=1
goto :eof

@echo off
rem The bluestep-gateway MCP server's header helper, for a Windows shell without Git Bash
rem (Codex runs this one through cmd.exe). Same job as b6p-mcp-headers beside it, which says why:
rem find b6p in trusted places only, run "b6p auth mcp-headers", which prints
rem {"Authorization":"Bearer ..."} from b6p's own token store. On failure: one line on stderr,
rem exit 1.
rem
rem Never the current folder: cmd.exe looks there before PATH, and a repository could ship its own
rem b6p.cmd. So no "where" (it searches the current folder too) and no bare "b6p": each absolute
rem PATH entry (X:\... or \\server\...) is checked by hand, relative and empty ones are skipped,
rem and NoDefaultCurrentDirectoryInExePath keeps npm's b6p.cmd from finding a "node" in the
rem current folder. No CALL with arguments and no delayed expansion: a path holding % or ! is
rem read once, as it is. The exit code is passed on by number (exit /b %%ERRORLEVEL%%, outside any
rem parenthesized block): run through "cmd /c", a bare "exit /b" ends with 0 even when b6p failed,
rem and the client would connect with no header.
setlocal DisableDelayedExpansion
set "NoDefaultCurrentDirectoryInExePath=1"
set "B6P="
set "SAFEPATH="
for %%D in ("%PATH:;=" "%") do (
  set "ENTRY=%%~D"
  call :entry
)
if not defined B6P if exist "%LOCALAPPDATA%\BlueStep\tools\b6p\b6p.exe" set "B6P=%LOCALAPPDATA%\BlueStep\tools\b6p\b6p.exe"
if not defined B6P if exist "%APPDATA%\npm\b6p.cmd" set "B6P=%APPDATA%\npm\b6p.cmd"
if not defined B6P (
  echo b6p-mcp-headers: b6p was not found on PATH or in the usual install folders; install b6p 1.8.1 or newer and run /b6p-setup. 1>&2
  exit /b 1
)
for %%F in ("%B6P%") do set "PATH=%%~dpF;%SAFEPATH%"
if "%~1"=="--url" if not "%~2"=="" (
  goto :withurl
)
"%B6P%" auth mcp-headers <nul
exit /b %ERRORLEVEL%

:withurl
"%B6P%" auth mcp-headers --url "%~2" <nul
exit /b %ERRORLEVEL%

:entry
rem One PATH entry, in ENTRY. Absolute only, and not the current folder.
if not defined ENTRY exit /b 0
set "HEAD=%ENTRY:~0,2%"
set "DRIVE=%ENTRY:~1,2%"
if not "%DRIVE%"==":\" if not "%HEAD%"=="\\" exit /b 0
for %%I in ("%ENTRY%") do if /i "%%~fI"=="%CD%" exit /b 0
if defined SAFEPATH (set "SAFEPATH=%SAFEPATH%;%ENTRY%") else set "SAFEPATH=%ENTRY%"
if defined B6P exit /b 0
if exist "%ENTRY%\b6p.exe" (set "B6P=%ENTRY%\b6p.exe" & exit /b 0)
if exist "%ENTRY%\b6p.cmd" set "B6P=%ENTRY%\b6p.cmd"
exit /b 0

@echo off
rem Reset the kit on Windows: deletes everything the kit made EXCEPT models\
rem (your FreeLLMAPI database, provider keys and kit.env stay).
rem   scripts\reset.bat        asks you to type RESET
rem   scripts\reset.bat /yes   no question
rem Nothing outside the kit folder is touched; your installed Claude app is not affected.
setlocal EnableExtensions
for %%I in ("%~dp0..") do set "KIT=%%~fI"
if not exist "%KIT%\scripts\versions.env" (echo ERROR: run this from the kit's scripts folder. & exit /b 1)

echo Kit folder: %KIT%
echo.
echo This will permanently DELETE:
echo     runtime\   = Node, Python, Git, FreeLLMAPI and Claude Code for EVERY system (re-downloaded on next run)
echo     data\      = Claude Code history and settings, logs, Claude Desktop import file,
echo                  and the kit's Claude Desktop window with its chats (close that window first)
echo     workspace\ = YOUR PROJECT FILES in the kit. Copy anything you want to keep first!
echo.
echo KEPT: models\  (FreeLLMAPI database, provider keys, encryption key, unified key)
echo.
if /i not "%~1"=="/yes" (
  set /p "ANSWER=Type RESET to continue: "
)
if /i not "%~1"=="/yes" if not "%ANSWER%"=="RESET" (echo Cancelled. Nothing was deleted. & exit /b 0)

rem Stop a gateway this computer started from the kit.
if exist "%KIT%\data\run\gateway.pid" (
  for /f "usebackq tokens=1,2" %%a in ("%KIT%\data\run\gateway.pid") do (
    if /i "%%a"=="%COMPUTERNAME%" (
      echo Stopping the running gateway (pid %%b^) ...
      taskkill /PID %%b /F >nul 2>&1
      timeout /t 2 /nobreak >nul
    )
  )
)

set "EMPTY=%TEMP%\claude-kit-empty-%RANDOM%"
mkdir "%EMPTY%" >nul 2>&1
for %%T in (runtime data workspace) do (
  if exist "%KIT%\%%T" (
    echo Deleting %%T\ ...
    rem robocopy /MIR with an empty folder also removes paths longer than 260 characters.
    robocopy "%EMPTY%" "%KIT%\%%T" /MIR /NFL /NDL /NJH /NJS /NP /R:1 /W:1 >nul
    rmdir /s /q "%KIT%\%%T" 2>nul
    if exist "%KIT%\%%T" echo   could not delete everything in %%T\ ^(is a program still using it?^)
  )
)
rmdir "%EMPTY%" 2>nul
echo.
echo Reset done. models\ was kept. Run windows.bat to set up again.
exit /b 0

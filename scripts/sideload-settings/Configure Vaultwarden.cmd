@echo off
setlocal
set "CIQ_SDK_PATH=%CONNECTIQ_SDK%"
if not defined CIQ_SDK_PATH if exist "%APPDATA%\Garmin\ConnectIQ\current-sdk.cfg" (
    set /p CIQ_SDK_PATH=<"%APPDATA%\Garmin\ConnectIQ\current-sdk.cfg"
)
if not exist "%CIQ_SDK_PATH%\bin\monkeybrains.jar" (
    echo Install or activate the Garmin Connect IQ SDK first.
    pause
    exit /b 1
)
where java.exe >nul 2>nul
if errorlevel 1 (
    echo Install the Java runtime used by the Garmin SDK.
    pause
    exit /b 1
)
set "VAULTWARDEN_MODE="
if /i "%~1"=="favourites" set "VAULTWARDEN_MODE=favourites"
if /i "%~1"=="service" set "VAULTWARDEN_MODE=service"
java --class-path "%CIQ_SDK_PATH%\bin\monkeybrains.jar" "%~dp0ConfigureVaultwarden.java" "%~dp0Vaultwarden-settings.json" "%~dp0Vaultwarden.SET" %VAULTWARDEN_MODE%
set "CIQ_RESULT=%ERRORLEVEL%"
pause
exit /b %CIQ_RESULT%

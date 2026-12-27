@rem SPDX-License-Identifier: GPL-2.0-only
@rem SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
@echo off
setlocal
if /i "%~1"=="ultra" (
    start "" conhost.exe powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0app\ultra.ps1"
) else (
    powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0app\terminal.ps1"
)

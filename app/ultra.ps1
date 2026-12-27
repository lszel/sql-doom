# SPDX-License-Identifier: GPL-2.0-only
# SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
param([switch]$Large)
Set-Location (Split-Path $PSScriptRoot)
$columns = if ($Large) { 160 } else { 240 }
$rows = if ($Large) { 51 } else { 75 }
$ErrorActionPreference='Stop'
if ([Console]::LargestWindowWidth -lt $columns -or [Console]::LargestWindowHeight -lt $rows) {
    try {
        . "$PSScriptRoot/console-size.ps1"
        Set-GameConsoleSize $columns $rows
    } catch {
        Write-Verbose $_
    }
    # If the host refuses font changes, use the largest available layout.
    $columns=[Math]::Min($columns,[Console]::LargestWindowWidth)
    $rows=[Math]::Min($rows,[Console]::LargestWindowHeight)
}
[Console]::SetBufferSize([Math]::Max($columns,[Console]::BufferWidth),[Math]::Max($rows,[Console]::BufferHeight))
[Console]::SetWindowSize($columns,$rows)
[Console]::SetBufferSize($columns,$rows)
[Console]::Title="SQL DOOM $($columns-1)x$($rows-1)"
& "$PSScriptRoot/terminal.ps1"

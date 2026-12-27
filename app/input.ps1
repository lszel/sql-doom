# SPDX-License-Identifier: GPL-2.0-only
# SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
param($raw,$writer,$root)
$ErrorActionPreference='Stop'
. "$root/keys.ps1"
$handler=[GameKeys]::new($writer)
$options=[System.Management.Automation.Host.ReadKeyOptions]'IncludeKeyDown,IncludeKeyUp,NoEcho'
while ($true) {
    if (!$raw.KeyAvailable) { [Threading.Thread]::Sleep(3); continue }
    $eventKey=$raw.ReadKey($options)
    $code=$eventKey.VirtualKeyCode
    if ($code -in 18,27,91,92 -and $eventKey.KeyDown) { $handler.Reset() }
    if ($eventKey.KeyDown -and $code -in 37,38,39,40,87,83,90,88) {
        $handler.Key(16,([int]$eventKey.ControlKeyState -band 16) -ne 0)
    }
    $handler.Key($code,$eventKey.KeyDown)
}

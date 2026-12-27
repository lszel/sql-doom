# SPDX-License-Identifier: GPL-2.0-only
# SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
param($stream,$slot,$ready,$owner)
$ErrorActionPreference='Stop'
try {
    while ($null -ne ($frame=$stream.ReadLine())) {
        if (!$frame.Contains('|')) { continue }
        $stamp=0L
        if ($frame[0] -eq '~') {
            $end=$frame.IndexOf('~',1)
            $stamp=[long]$frame.Substring(1,$end-1)
            $frame=$frame.Substring($end+1)
        }
        [Threading.Monitor]::Enter($slot.SyncRoot)
        try {
            if ($stamp -and $stamp -le $slot.Stamp) { continue }
            $slot.Stamp=$stamp
            $slot.Frame=$frame
            [void]$ready.Set()
        } finally { [Threading.Monitor]::Exit($slot.SyncRoot) }
    }
} catch { $slot.Failure=$_ }
finally {
    if ($owner) { $slot.Done=$true }
    [void]$ready.Set()
}

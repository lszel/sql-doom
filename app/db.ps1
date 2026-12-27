# SPDX-License-Identifier: GPL-2.0-only
# SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
$sid = [guid]::NewGuid().ToString()
function Start-DatabaseClient([string]$Options='') {
    $db = New-Object System.Diagnostics.Process
    $db.StartInfo.FileName = 'docker.exe'
    $db.StartInfo.WorkingDirectory = Split-Path $PSScriptRoot
    $db.StartInfo.Arguments = "compose exec -T postgres stdbuf -o0 psql -XqAt -v ON_ERROR_STOP=1 -U doom -d doom -v sid=$sid $Options"
    $db.StartInfo.UseShellExecute = $false
    $db.StartInfo.RedirectStandardInput = $true
    $db.StartInfo.RedirectStandardOutput = $true
    $db.StartInfo.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
    [void]$db.Start()
    return $db
}

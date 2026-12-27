# SPDX-License-Identifier: GPL-2.0-only
# SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot)
if (!(Test-Path app/.env)) {
    "POSTGRES_PASSWORD=$([guid]::NewGuid().ToString('N'))" | Set-Content app/.env -Encoding ascii
}
Write-Host "  DOOM     Starting PostgreSQL..." -ForegroundColor Yellow
docker compose up -d --wait postgres
if ($LASTEXITCODE) { throw "PostgreSQL startup failed" }

. "$PSScriptRoot/db.ps1"
$width=[Console]::WindowWidth
$height=[Console]::WindowHeight
$oldEncoding = [Console]::OutputEncoding
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
try {
    docker compose exec -T postgres stdbuf -o0 psql -XqAt -v ON_ERROR_STOP=1 -v loading=1 -v cols=$($width) -v rows=$($height) -U doom -d doom -f /sql/bootstrap.sql
    if ($LASTEXITCODE) { throw "Database initialization failed" }
} catch {
    [Console]::OutputEncoding = $oldEncoding

    throw
}
$render="-v term_w=$width -v term_h=$height -v cores=$([Environment]::ProcessorCount) -f /sql/windows.sql"
$screen = Start-DatabaseClient $render
$keys = Start-DatabaseClient
# Drain the empty result lines from game.command even during long sessions.
$keys.BeginOutputReadLine()
$helpers = @()
$stdout = [Console]::OpenStandardOutput()
$reader = [powershell]::Create()
try {
    $inputWriter=[IO.TextWriter]::Synchronized($keys.StandardInput)
    $lanes=[int]$screen.StandardOutput.ReadLine()
    if ($lanes -notin 1,3,4) { throw 'Invalid renderer configuration' }
    # begin_run must commit before helpers, clock and input check game.playing.
    $initial=$screen.StandardOutput.ReadLine()
    if (!$initial) { throw 'No PostgreSQL frame' }
    $firstStamp=0L
    if ($initial -match '^~([0-9]+)~') { $firstStamp=[long]$Matches[1] }
    $initial=$initial -replace '^~[0-9]+~',''
    for ($i=1; $i -lt $lanes; $i++) {
        $helpers += Start-DatabaseClient "-v helper=1 $render"
    }
    $sources = @($screen) + $helpers
    $slot=[hashtable]::Synchronized(@{Stamp=$firstStamp;Frame=$initial;Done=$false})
    $ready=[Threading.AutoResetEvent]::new($true)
    $workers=@()
    $receiver=Get-Content "$PSScriptRoot/receive.ps1" -Raw
    foreach ($source in $sources) {
        $worker=[powershell]::Create()
        $workers+=$worker
        [void]$worker.AddScript($receiver).AddArgument($source.StandardOutput).AddArgument($slot).AddArgument($ready).AddArgument(($source -eq $screen))
        [void]$worker.BeginInvoke()
    }
    $clock = Start-DatabaseClient '-f /sql/clock.sql'
    $clock.BeginOutputReadLine()
    [Console]::Clear()
    [Console]::CursorVisible = $false
    $inputScript=Get-Content "$PSScriptRoot/input.ps1" -Raw
    [void]$reader.AddScript($inputScript).AddArgument($Host.UI.RawUI).AddArgument($inputWriter).AddArgument($PSScriptRoot)
    $inputJob=$reader.BeginInvoke()
    $previousSize = "$width/$height"
    while ($true) {
        if ($inputJob -and $inputJob.IsCompleted) {
            [void]$reader.EndInvoke($inputJob)
            $inputJob=$null
        }
        if ($slot.Failure) { throw $slot.Failure }
        if ($slot.Done) { break }
        if (!$ready.WaitOne(200)) { continue }
        [Threading.Monitor]::Enter($slot.SyncRoot)
        try {
            $line=$slot.Frame
            $slot.Frame=$null
        } finally { [Threading.Monitor]::Exit($slot.SyncRoot) }
        if (!$line) { continue }
        $width=[Console]::WindowWidth
        $height=[Console]::WindowHeight
        $size = "$width/$height"
        if ($size -ne $previousSize) {
            [Console]::Clear()
            if ($width -gt 0 -and $height -gt 0) {
                $inputWriter.WriteLine("UPDATE game.terminal_size SET cols=$width,rows_=$height WHERE sid=:'sid';")
            }
            $previousSize = $size
        }
        if (!$line.StartsWith("$size|",[StringComparison]::Ordinal)) { continue }
        $out=$line.Substring($size.Length+1)
        if ($out.Length) {
            $bytes=[Text.Encoding]::UTF8.GetBytes($out.ToString())
            $stdout.Write($bytes,0,$bytes.Length)
        }
        if ($keys.HasExited) { throw 'Input channel failed' }
        if ($clock.HasExited -and $clock.ExitCode) { throw 'Simulation clock failed' }
    }
    $screen.WaitForExit()
    if ($screen.ExitCode) { throw 'Stream failed' }
} finally {
    $reader.Stop()
    $reader.Dispose()
    [Console]::Write("$([char]27)[0m")

    [Console]::OutputEncoding = $oldEncoding
    [Console]::CursorVisible = $true
    [Console]::WriteLine()
    if (!$keys.HasExited -and !$screen.HasExited) {
        $keys.StandardInput.WriteLine("SELECT game.command('$sid','q');")
    }
    $keys.StandardInput.Close()
    foreach ($db in (@($keys,$screen,$clock) + $helpers)) {
        if (!$db) { continue }
        if (!$db.WaitForExit(2000)) { $db.Kill() }
        $db.Dispose()
    }
    foreach ($worker in $workers) { $worker.Dispose() }
    if ($ready) { $ready.Dispose() }
}

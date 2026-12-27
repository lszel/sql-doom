# SPDX-License-Identifier: GPL-2.0-only
# SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
# Windows PowerShell has no cmdlet for the current console's font.
# Bind only the native console calls, using the Windows system library.
function Set-GameConsoleSize([int]$width,[int]$height) {
    $assembly=[AppDomain]::CurrentDomain.DefineDynamicAssembly(
        [Reflection.AssemblyName]::new('SqlDoomConsole'),[Reflection.Emit.AssemblyBuilderAccess]::Run)
    $type=$assembly.DefineDynamicModule('Console').DefineType('ConsoleSize','Public')
    foreach ($name in 'GetCurrentConsoleFontEx','SetCurrentConsoleFontEx') {
        $method=$type.DefinePInvokeMethod($name,'kernel32.dll','Public,Static,PinvokeImpl',
            'Standard',[bool],[type[]]@([IntPtr],[bool],[IntPtr]),'Winapi','Unicode')
        $method.SetImplementationFlags('PreserveSig')
    }
    $method=$type.DefinePInvokeMethod('GetStdHandle','kernel32.dll','Public,Static,PinvokeImpl',
        'Standard',[IntPtr],[type[]]@([int]),'Winapi','Unicode')
    $method.SetImplementationFlags('PreserveSig')
    $api=$type.CreateType()
    $handle=$api::GetStdHandle(-11)
    # CONSOLE_FONT_INFOEX contains an 8-byte header and a pair of 16-bit dimensions.
    $info=[Runtime.InteropServices.Marshal]::AllocHGlobal(84)
    try {
        [Runtime.InteropServices.Marshal]::WriteInt32($info,84)
        if (!$api::GetCurrentConsoleFontEx($handle,$false,$info)) { return }
        $oldHeight=[Runtime.InteropServices.Marshal]::ReadInt16($info,10)
        $scale=[Math]::Min([Console]::LargestWindowWidth/$width,[Console]::LargestWindowHeight/$height)
        $start=[int][Math]::Floor($oldHeight*$scale)
        for ($size=$start; $size -ge 5; $size--) {
            [Runtime.InteropServices.Marshal]::WriteInt32($info,8,($size -shl 16))
            if (!$api::SetCurrentConsoleFontEx($handle,$false,$info)) { break }
            if ([Console]::LargestWindowWidth -ge $width -and [Console]::LargestWindowHeight -ge $height) { return }
        }
    } finally {
        [Runtime.InteropServices.Marshal]::FreeHGlobal($info)
    }
}

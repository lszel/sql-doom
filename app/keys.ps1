# SPDX-License-Identifier: GPL-2.0-only
# SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
class GameKeys {
    [IO.TextWriter]$writer
    [hashtable]$down = @{}
    GameKeys([IO.TextWriter]$output) { $this.writer=$output }
    [void] Key([int]$code,[bool]$pressed) {
        # A physical alias must not release another key still held down.
        $key=(@{32=70;37=65;38=87;39=68;40=83})[$code]
        if (!$key) { $key=$code }
        if ($pressed) {
            if ($this.down.ContainsKey($code)) { return }
            $duplicate=$this.down.ContainsValue($key)
            $this.down[$code]=$key
            if ($duplicate) { return }
        } else {
            if (!$this.down.ContainsKey($code)) { return }
            $this.down.Remove($code)
            if ($this.down.ContainsValue($key)) { return }
        }
        $this.writer.WriteLine("SELECT game.windows_key(:'sid',$code,$pressed);")
    }
    [void] Reset() {
        $this.down.Clear()
        $this.writer.WriteLine("SELECT game.key_event(:'sid','*',false);")
    }
}

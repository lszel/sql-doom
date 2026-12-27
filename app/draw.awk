# SPDX-License-Identifier: GPL-2.0-only
# SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
# SQL already placed every row. Clear the old margins once after a resize.
/^[0-9]+\/[0-9]+[|]/ {
    bar=index($0,"|")
    size=substr($0,1,bar-1)
    if (size!=last) printf "\033[2J"
    last=size
    sub(/\r$/, "")
    printf "%s",substr($0,bar+1)
    fflush()
}

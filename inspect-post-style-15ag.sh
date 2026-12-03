#!/bin/bash
set -euo pipefail
umask 077
[[ $# == 0 ]] || exit 2
[[ "$(sw_vers -buildVersion)" == 25G83 && "$(uname -m)" == arm64 ]] || { echo "15AG BLOCKED: guest identity"; exit 2; }
prior="$HOME/sg15ac-re"
work="$HOME/sg15ag-re"
sl=/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight
[[ -d "$prior" && ! -L "$prior" && -f "$prior/sl.identity.log" && ! -L "$prior/sl.identity.log" && ! -e "$work" && ! -L "$work" ]] || { echo "15AG BLOCKED: workspace or prior identity"; exit 2; }
tool="$(xcrun --find dyld_info)"
mkdir -m 700 "$work"
"$tool" -uuid -linked_dylibs "$sl" >"$work/sl.identity.log"
cmp "$prior/sl.identity.log" "$work/sl.identity.log" || { echo "15AG BLOCKED: SkyLight image identity changed"; exit 2; }
# Read-only: stream one internal function, bounded to 240 subsequent rows.
# Retain no whole-framework disassembly. Count matching labels and truncation.
if "$tool" -disassemble "$sl" 2>"$work/sl.errors.log" |
    awk '
    /^[[:space:]]*[^[:space:]]*postEventsWithStyle[^[:space:]]*:[[:space:]]*$/ {
        matches++
        if(matches==1) { print; active=1; next }
    }
    active && /^[[:space:]]*_[^[:space:]]+:[[:space:]]*$/ {
        print "NEXT LABEL " $0; active=0
    }
    active {
        if(++n<=240) print
        else { truncated=1; active=0 }
    }
    END { printf "15AG LABELS %d ROWS %d TRUNCATED %d\n",matches+0,n+0,truncated+0 }
    ' >"$work/post-style.log"; then
    echo "15AG DISASSEMBLY exit=0"
else
    echo "15AG DISASSEMBLY pipeline failed"
fi
# Compact relay: show first 32 rows plus control transfers with the preceding
# four rows for argument setup. The bounded original excerpt stays intact.
awk '
    {
        ring[NR%5]=$0
        if(NR<=32) { print NR ": " $0; last=NR }
        else if($0 ~ /[[:space:]](bl|blr|blraa|blrab|b|b\.[a-z]+|cbz|cbnz|tbz|tbnz|ret|retab)[[:space:]]/ ||
                $0 ~ /[[:space:]](ret|retab)[[:space:]]*$/) {
            if(++branches<=40) {
                for(i=NR-4;i<=NR;i++) if(i>last && i>0) print i ": " ring[i%5]
                last=NR
            }
        }
    }
    END { print "15AG BRANCH WINDOWS " branches+0 }
' "$work/post-style.log"
tail -n 1 "$work/post-style.log"
head -n 20 "$work/sl.errors.log"
echo "15AG ACQUISITION RETURNED: no posting or system modification"

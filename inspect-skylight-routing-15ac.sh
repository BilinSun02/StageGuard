#!/bin/bash
set -euo pipefail
umask 077
[[ $# == 0 ]] || exit 2
[[ "$(sw_vers -buildVersion)" == 25G83 && "$(uname -m)" == arm64 ]] || { echo "15AC BLOCKED: guest build/arch"; exit 2; }
prior="$HOME/sg15ab-re"
work="$HOME/sg15ac-re"
sl=/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight
[[ -d "$prior" && ! -L "$prior" && ! -e "$work" && ! -L "$work" ]] || { echo "15AC BLOCKED: workspace"; exit 2; }
for file in cg.identity.log cg.symbols.log sl.identity.log sl.symbols.log; do
    [[ -f "$prior/$file" && ! -L "$prior/$file" ]] || exit 2
    echo "15AC PRIOR $file"
    cat "$prior/$file"
done
tool="$(xcrun --find dyld_info)"
mkdir -m 700 "$work"
"$tool" -uuid -linked_dylibs "$sl" >"$work/sl.identity.log"
cmp "$prior/sl.identity.log" "$work/sl.identity.log" || { echo "15AC BLOCKED: SkyLight identity output changed"; exit 2; }
# Stream only target function labels and bounded following instructions, with
# a small format sample and candidate reference lines if labels are absent.
# No full disassembly or shared-cache extraction is saved.
if "$tool" -disassemble "$sl" 2>"$work/sl.errors.log" |
    awk '
    NR<=16 { print "FORMAT " $0 }
    /^[[:space:]]*(_?SLEventPost(ToPid|ToPSN)?|_?SLEventTapCreate(ForPid|ForPSN)?):[[:space:]]*$/ {
        print "FUNCTION " $0; hits++; remaining=90; next
    }
    remaining>0 { print; remaining--; next }
    /SLEventPost|SLEventTapCreate/ { if (++refs<=40) print "REFERENCE " $0 }
    END { print "15AC LABELS " hits+0; print "15AC REFERENCES " refs+0 }
    ' >"$work/sl.routing.log"; then
    echo "15AC DISASSEMBLY exit=0"
else
    echo "15AC DISASSEMBLY pipeline failed"
fi
cat "$work/sl.routing.log"
head -n 20 "$work/sl.errors.log"
echo "15AC ACQUISITION RETURNED: inspect actual labels and excerpts; no runtime experiment"

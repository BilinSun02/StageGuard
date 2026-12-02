#!/bin/bash
# Guest-only navigation, no permission modification or StageGuard launch.
set -euo pipefail
sw_vers
sysctl kern.boottime
inventory=/tmp/sg14b-reconciled/inventory
if [[ -x "$inventory" ]]; then
    for role in original testbench probe; do
        echo "INVENTORY $role"
        "$inventory" "$role"
    done
else
    echo "Prior inventory helper missing after restart"
fi
open 'x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders'
echo "NAVIGATION REQUESTED: verify Files and Folders visually; no setting changed"

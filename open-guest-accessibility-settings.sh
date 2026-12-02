#!/bin/bash
# Open the normal guest Accessibility privacy pane; no permission modification.
set -euo pipefail
open 'x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility'
echo "NAVIGATION REQUESTED: visually verify Accessibility pane before selecting exact testbench"

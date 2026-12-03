#!/bin/bash
# Navigation only; no permission changes, launch of test app, or input injection.
set -euo pipefail
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 && "$HOME" == /Users/personal ]] || { echo "15WN BLOCKED: wrong guest"; exit 2; }
[[ "$(sw_vers -productVersion)" == 26.6.2 && "$(sw_vers -buildVersion)" == 25G83 ]] || { echo "15WN BLOCKED: unexpected guest OS"; exit 2; }
[[ $# == 1 ]] || { echo "15WN BLOCKED: expected access or legacy or monitor"; exit 2; }
case "$1" in
    access) url='x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility' ;;
    legacy) url='x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility' ;;
    monitor) url='x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ListenEvent' ;;
    *) echo "15WN BLOCKED: expected access or legacy or monitor"; exit 2 ;;
esac
/usr/bin/open "$url"
echo "15WN URL OPEN RETURNED: $1; verify actual Settings pane visually"

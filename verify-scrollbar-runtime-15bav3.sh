#!/bin/bash
# Optional fresh scrollbar cycle for 15baV3 guest UI navigation only; not a runtime requirement.
set -euo pipefail
export LC_ALL=C
umask 077
fail() { echo "SCROLLBAR BLOCKED: $*" >&2; exit 2; }
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 && "$HOME" == /Users/personal ]] || fail "wrong guest"
[[ "$(sw_vers -productVersion)" == 26.6.2 && "$(sw_vers -buildVersion)" == 25G83 ]] || fail "unexpected guest OS"
[[ $# == 1 ]] || fail "expected enable or restore"
key=AppleShowScrollBars
state="$HOME/sg15bav3-scrollbar-runtime"
original="$state/original"
read_value() {
    local value kind
    if value="$(/usr/bin/defaults read -g "$key" 2>&1)"; then
        case "$value" in
            Automatic|WhenScrolling|Always) ;;
            *) echo "SCROLLBAR BLOCKED: unexpected preference value" >&2; return 2 ;;
        esac
        kind="$(/usr/bin/defaults read-type -g "$key" 2>&1)" || return 2
        [[ "$kind" == "Type is string" ]] || { echo "SCROLLBAR BLOCKED: unexpected preference type" >&2; return 2; }
        printf '%s\n' "$value"
    elif [[ "$value" == *"$key"* && "$value" == *"does not exist"* ]]; then
        printf '%s\n' absent
    else
        echo "$value" >&2
        return 2
    fi
}
case "$1" in
    enable)
        [[ ! -e "$state" && ! -L "$state" ]] || fail "preserve existing state; use restore"
        [[ -f /tmp/sg15bav3.sh && ! -L /tmp/sg15bav3.sh ]] || fail "runtime helper missing"
        [[ "$(git hash-object /tmp/sg15bav3.sh)" == ca6adecf5433d6e8e0408db4445ee097891badef ]] || fail "runtime helper pin"
        /bin/bash /tmp/sg15bav3.sh verify || fail "protected/unconsumed verification"
        prior="$HOME/sg15bav2-scrollbar-runtime/original"
        [[ -f "$prior" && ! -L "$prior" && "$(cat "$prior")" == absent ]] || fail "prior cleanup record mismatch"
        before="$(read_value)" || fail "original state not established; no write"
        [[ "$before" == absent ]] || fail "prior restored preference no longer matches; no write"
        mkdir -m 700 "$state"
        (set -o noclobber; printf '%s\n' "$before" >"$original")
        echo "SCROLLBAR ORIGINAL: $before"
        if [[ "$before" != Always ]]; then
            /usr/bin/defaults write -g "$key" -string Always || fail "write failed; preserve original and use restore"
        fi
        [[ "$(read_value)" == Always ]] || fail "verification failed; preserve original and use restore"
        echo "SCROLLBAR ENABLED: Always; restore after scoped trial cleanup"
        ;;
    restore)
        [[ -d "$state" && ! -L "$state" && -f "$original" && ! -L "$original" ]] || fail "original record missing; do not guess"
        [[ "$(stat -f '%Lp %Su' "$state")" == "700 personal" && "$(stat -f '%Lp %Su' "$original")" == "600 personal" ]] || fail "original record owner/mode mismatch"
        before="$(cat "$original")"
        case "$before" in Automatic|WhenScrolling|Always|absent) ;; *) fail "invalid saved original" ;; esac
        current="$(read_value)" || fail "current state unknown"
        if [[ "$current" != "$before" ]]; then
            [[ "$current" == Always ]] || fail "unexpected external change; do not overwrite"
            if [[ "$before" == absent ]]; then
                /usr/bin/defaults delete -g "$key"
            else
                /usr/bin/defaults write -g "$key" -string "$before"
            fi
        fi
        [[ "$(read_value)" == "$before" ]] || fail "restoration not verified"
        echo "SCROLLBAR RESTORED: $before"
        ;;
    *) fail "expected enable or restore" ;;
esac

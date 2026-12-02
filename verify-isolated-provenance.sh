#!/bin/bash
# SG-CONTROL-POLICY-11e evidence reconciliation only; no app execution.
set -euo pipefail
base=/tmp/sg11d-isolated
root=/tmp/sg10d/StageGuard-095a5bb7bd6fe6cb649544e502012de613ee79de
app="$base/StageGuardNegativeProbe.app"
exe="$app/Contents/MacOS/StageGuard"
fail() { printf 'RECONCILE BLOCKED: %s\n' "$*"; exit 2; }
for marker in prepared launch-started startup menu-ready checked; do
    if [[ -e "$base/$marker" ]]; then printf 'MARKER %s present\n' "$marker"
    else printf 'MARKER %s absent\n' "$marker"; fi
done
[[ -f "$base/prepared" && -f "$base/launch-started" && ! -e "$base/startup" ]] || fail "unexpected phase state"
revision="$(cat "$base/revision")"
stored="$(cat "$base/probe-digest")"
actual="$(shasum -a 256 "$exe" | awk '{print $1}')"
manifest_revision="$(shasum -a 1 "$base/source-manifest" | awk '{print $1}')"
manifest_digest="$(shasum -a 256 "$base/source-manifest" | awk '{print $1}')"
printf 'STORED REVISION=%s length=%d\n' "$revision" "${#revision}"
printf 'MANIFEST REVISION=%s\n' "$manifest_revision"
printf 'STORED SHA256=%s length=%d\n' "$stored" "${#stored}"
printf 'ACTUAL SHA256=%s\n' "$actual"
printf 'MANIFEST SHA256=%s\n' "$manifest_digest"
[[ "$revision" =~ ^[0-9a-f]{40}$ && "$stored" =~ ^[0-9a-f]{64}$ ]] || fail "stored hash format invalid"
[[ "$revision" == "$manifest_revision" && "$stored" == "$actual" ]] || fail "saved versus recomputed identity mismatch"
cd -P "$root"
shasum -a 256 -c "$base/source-manifest"
grep -Fx "let stageGuardBuildRevision = \"$revision\"" "$base/BuildProvenance.swift" || fail "generated revision mismatch"
grep -Fx "let stageGuardBuildRevisionSource = \"instrumentedNegativeProbe\"" "$base/BuildProvenance.swift" || fail "generated source kind mismatch"
grep -Fx "let stageGuardBuildSourceSHA256 = \"$manifest_digest\"" "$base/BuildProvenance.swift" || fail "generated source digest mismatch"
codesign --verify --strict --verbose=2 "$app"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")" == local.stageguard.negativeprobe ]] || fail "wrong bundle identifier"
grep -F 'pid=20143 ' "$base/negative.log" | grep -F "buildRevision=$revision " | grep -F "buildSourceSHA256=$manifest_digest " | grep -F 'revisionSource=instrumentedNegativeProbe ' || fail "previous launch provenance missing"
printf 'ORIGINAL INVENTORY\n'
"$base/inventory" original
printf 'PROBE INVENTORY\n'
[[ "$("$base/inventory" probe)" == 0 ]] || fail "probe unexpectedly running"
echo 0
echo "RECONCILE PASS: saved hashes, manifest, signature and previous launch provenance agree"
echo "RECONCILE EXIT=0"

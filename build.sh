#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then echo "Build requires macOS and Xcode Command Line Tools." >&2; exit 1; fi
if ! xcode-select -p >/dev/null 2>&1; then echo "Run xcode-select --install first." >&2; exit 1; fi
APP="$PWD/build/StageGuard.app"
mkdir -p "$APP/Contents/MacOS"
# Embed build provenance in the executable, not just the bundle metadata.
# An archive directory name is a declared revision, not a cryptographic proof.
revision=unknown
revision_source=unlabelled
if [[ -e .git ]]; then
    revision="$(git rev-parse HEAD)"
    revision_source=gitHEAD
elif [[ "$(basename "$PWD")" =~ ^[Ss]tage[Gg]uard-([0-9a-f]{40})$ ]]; then
    revision="${BASH_REMATCH[1]}"
    revision_source=archiveDirectory
fi
if [[ ! "$revision" =~ ^[0-9a-f]{40}$ ]]; then revision=unknown; revision_source=unlabelled; fi
source_sha="$(shasum -a 256 Sources/Policy.swift Sources/RecoverySessionPolicy.swift Sources/RecoveryApprovalProvider.swift Sources/ContinuousDragObservationPolicy.swift Tools/ContinuousDragRegistration.swift Sources/MacStage.swift Sources/main.swift Info.plist build.sh | shasum -a 256 | cut -d " " -f 1)"
[[ "$source_sha" =~ ^[0-9a-f]{64}$ ]]
PROVENANCE_TMP="$(mktemp -d)"
trap 'rm -rf "$PROVENANCE_TMP"' EXIT
cat > "$PROVENANCE_TMP/BuildProvenance.swift" <<EOF
let stageGuardBuildRevision = "$revision"
let stageGuardBuildRevisionSource = "$revision_source"
let stageGuardBuildSourceSHA256 = "$source_sha"
EOF
xcrun swiftc -swift-version 5 -O -D STAGEGUARD_BUILD_PROVENANCE -framework AppKit -framework ApplicationServices -framework CoreGraphics -framework LocalAuthentication Sources/Policy.swift Sources/RecoverySessionPolicy.swift Sources/RecoveryApprovalProvider.swift Sources/ContinuousDragObservationPolicy.swift Tools/ContinuousDragRegistration.swift Sources/MacStage.swift Sources/main.swift "$PROVENANCE_TMP/BuildProvenance.swift" -o "$APP/Contents/MacOS/StageGuard"
echo "Build provenance: revision=$revision source=$revision_source sourceSHA256=$source_sha"
cp Info.plist "$APP/Contents/Info.plist"
# Use a persistent local code-signing identity when explicitly supplied.
# An invalid identity fails the build; never silently fall back to ad-hoc signing.
SIGN_IDENTITY="${STAGEGUARD_SIGN_IDENTITY:--}"
codesign --force --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"
echo "Built: $APP"
echo 'Launch with: open build/StageGuard.app'

# StageGuard 0.1.0 — experimental

A small, native Swift menu-bar agent for additive activation under Apple's Stage Manager. It is independent of DockPull: it does not intercept Dock actions, change Spaces, or move windows between desktops.

## Build and run

Requires macOS with native Stage Manager and Xcode Command Line Tools. The private Accessibility action and attributes must be exposed by the installed macOS version. macOS 27 has been reported to expose these together; compatibility with older versions is unverified. The first prototype supports one active display only.

```sh
# If you don't already have Apple's command line tools:
xcode-select --install
# After installation, from this directory:
./build.sh
open build/StageGuard.app
```

The build uses the system Swift compiler, links system frameworks, and signs the local app ad hoc by default. No sudo, Homebrew, dependencies, login item, or SIP changes. The app starts in Observe mode each time.

### Accessibility authorization and signing

Choose **Request Accessibility Permission** in the SG? menu; allow the app in System Settings → Privacy & Security → Accessibility (shown as **Device Control and Data Access** on the macOS 27.2 test bench). If necessary, quit and relaunch the same signed bundle without rebuilding it. StageGuard requires `AXIsProcessTrusted()` to return true before reading stage data or attempting recovery. The prompt's return value and the separate event-posting preflight do not substitute for Accessibility trust.

Rebuilding an ad-hoc signed app can require granting access again. To use an existing persistent code-signing identity in your keychain instead:

```sh
security find-identity -v -p codesigning
STAGEGUARD_SIGN_IDENTITY="YOUR_IDENTITY_NAME_OR_SHA1" ./build.sh
codesign -dr - build/StageGuard.app
open build/StageGuard.app
```

Keep the same bundle identifier, signing identity and application path across builds. The build verifies the resulting signature and fails if the requested identity cannot sign; it does not create or install a certificate or silently fall back to ad-hoc signing. Persistent signing may help keep authorization across rebuilds but does not guarantee it.

If the switch is enabled yet StageGuard says Accessibility permission required, select **Log Permission Diagnostics** in the menu and inspect the log. It also records permission diagnostics at launch, after a permission request and when Accessibility trust changes during polling. Look for `axTrusted=` and `postEvent=`, along with the running bundle ID, path, PID and OS version. `promptReturned=false` can be normal before the asynchronous request is approved. Compare the running path with the bundle you authorized. If needed, quit all StageGuard processes and reset only its Accessibility authorization with `tccutil reset Accessibility local.stageguard`; launch the same bundle, request access and authorize again. Do not disable SIP or edit the TCC database. An enabled switch with a false trust result is still an unresolved authorization failure, not permission to bypass the gate.

## First smoke test

1. Turn native Stage Manager on. Temporarily disable DockDoor or other window managers to isolate the experiment. Use a single display.
2. Open two ordinary apps (e.g. Finder and TextEdit) and manually group them using Stage Manager. Keep a third app in a separate stage. Avoid full-screen windows and minimized windows for this test.
3. Choose **Observe only**; wait until the status reads Observing. Click the third app in the Dock or create a window using its Dock menu. Allow the stage transition to finish. Open the diagnostic log (preferably after pausing, to avoid introducing another transition). Expected: `transition ... candidates=[[...]]` with the IDs of the displaced stage. If `candidates=[]`, don't enable enforcement yet. Send the relevant log lines and `sw_vers` output.
4. Recreate the original stage. Choose **Preserve existing windows** and wait until the menu reports Preserving existing windows. Repeat the operation. Expected: the new window stays on stage, and the displaced group reappears; the log records `AXAddToStage accepted` and `Merge verified`. The status is an inference from observed IDs, not a visual proof.
5. Test opening a new window from a Dock menu, switching apps with Cmd-Tab, and selecting existing windows from an app's Window menu. These are not individually hooked; they are detected by their resulting stage transitions. Check whether the newly opened window retains focus. Focus and geometry are not actively restored by this prototype.
6. Choose **Pause (native behavior)** before intentionally switching to a separate stage. Pause stops the timer and future merge attempts; it does not undo previous merges. Quit to stop the agent entirely.

If `AXAddToStage` reports success but the prior windows stay in the strip, the experimental **Preserve with Shift-click fallback** mode tries one synthetic Shift-click on that group. It requires an unchanged stage, an idle keyboard and pointer, and a fresh accessibility hit test on the exact thumbnail. When a click restores only part of a group, StageGuard checks that the destination and restored windows remain visible before requesting the remaining group. It allows up to four group requests per transition. If an exact thumbnail is unavailable, the fallback can try one native strip-reveal gesture (move the idle pointer to the middle of the left screen edge), then wait and retry the exact thumbnail check once. It never clicks a guessed location or changes window geometry to reveal the strip. A changed snapshot, foreground app, active Space or busy input prevents the retry. Stage membership may settle before the foreground PID; the initial fallback waits within the existing deadline for a known destination-stage owner, then pins that PID. Subsequent changes cancel the pending gesture. Logs record `Fallback setup`, foreground pinning, cancellation, invocation and timeout reason; confirm `mode=preserveWithDrag` when testing no-Shift mode. This mode can move the pointer or affect focus. The ordinary Preserve mode uses the accessibility action alone.

**Preserve with drag fallback (no Shift, experimental)** uses the same AX-first policy, then tries the native thumbnail-to-center-stage drag instead of Shift-click. It never posts a keyboard event, requires an exact WindowManager and system-wide AX hit on the thumbnail, requires a stage window under the center drop point and sends a short, bounded left-button drag with an explicit mouse-up. It uses the same bounded strip reveal and delayed retry; keyboard, button and scroll activity during the reveal interval cancels the retry. It does not fall back to Shift-click. Each drag explicitly assigns one positive mouse event number to all down/dragged/up events and checks the local field readback before posting. The `Drag plan` log records the source/destination, original and assigned event numbers, event types, flags, click states, pre-post timestamps, event tap and actual submission duration. It is written after mouse-up on submission, so it cannot delay the drag itself. The `Drag verification` log marks a fresh four-second observation window after submission, without rearming the fallback. The macOS 27.2 bench verified consistent local event numbering but did not group a window. The next isolated experiment uses the session event tap for all drag events (matching the posting location in Chromium's macOS 27 remote-drag compatibility change), leaving the event source, timestamp assignment and intended spacing unchanged. Logs add timestamps immediately before/after each local post call, per-call durations and inter-call gaps. Zero local timestamps do not prove delivery failure, and local readback does not prove delivery. The reveal and Shift-click paths still use the HID event tap. See https://chromium.googlesource.com/chromium/src/+/4e33c976af4f92dc0e79b18a0b19dd7f17ed2ee7 for the external compatibility lead. The session-tap experiment also timed out on the bench. This candidate adds an attempt-scoped, listen-only annotated-session mouse tap for down/drag/up, with a random nonzero correlation tag in each submitted drag event. It records only tagged event metadata (unmatched events are counted without recording their positions or timestamps); no keyboard events are observed. Select **Request Mouse Diagnostic Permission** if necessary, authorize Input Monitoring where macOS presents it, and relaunch the same bundle; check `listenEvent=true`. If the tap cannot be installed, normal drag behavior is retained and the log explicitly reports the missing observer. The tap is removed after each attempt, with a 250 ms drain after mouse-up, and never intercepts or modifies input. `Drag receipt` shows tagged event sequence, timestamps, numbers, coordinates, flags, source and target PID fields, unmatched counts and tap health. A complete sequence is evidence only at that tap, not proof that WindowManager handled it. Zero tagged samples may mean tag loss, routing, or observer failure; do not infer rejection. A posted drag is not proof of delivery or grouping. Native dragging may alter bounds or focus; verify on the bench before relying on this mode. The app does not actively raise or refocus windows in this version.

Baseline, transition and recovery logs now include front-to-back window IDs, owner PIDs, bounds and foreground PID. `Merge outcome` distinguishes missing IDs, unexpected arrivals, missing windows still in the strip and mixed groups. Membership verification is not occlusion or keyboard-focus verification: CoreGraphics can report a window that is fully covered. The logs do not prove which exact window has keyboard focus.

Log: `~/Library/Logs/StageGuard.log`. It records window IDs, Space IDs, modes, outcomes and permission diagnostics (including local bundle/executable paths, which can contain a username), not window titles, contents or screenshots. Redact personal path components when sharing logs. The file remains after quitting. Remove it manually if desired. No network calls are made.

## How it works

- A utility-priority serial dispatch queue samples WindowManager Accessibility metadata and CoreGraphics window metadata every 450 ms in Observe/Preserve modes. The timer is disabled in Pause. Actual resource usage needs to be measured on macOS.
- The snapshot excludes window IDs that appear in the Stage Manager strip and uses ordinary, normal-layer, largely on-screen app windows as the visible-stage approximation. Small, floating, nonstandard or unusual windows may be missed.
- A read-only dynamically loaded SkyLight `SLSGetActiveSpace` call guards against merging across desktops. Space/display/sleep/session notifications invalidate the baseline. The app does not call private window mutation APIs.
- Two identical snapshots establish stability. If a previously populated AX strip temporarily becomes empty while any of its prior group IDs are not all visible, StageGuard holds the last coherent baseline for at most three seconds. If the strip remains unavailable, it fails closed and accepts only a stable snapshot as a no-mutation rebase; the grace does not restart for the same baseline. This covers stage replacement where the previous on-stage window disappears at the same time as the AX strip. A group becomes eligible only if every member was visible before, is no longer visible, and a new window appeared on the same desktop. Mixed groups are rejected. AX group identity is read from `AXWindowsIDs`, not inferred from window titles or app names.
- Immediately before each mutation the agent rereads membership. It uses `AXAddToStage` as the primary operation and reserves the synthetic click for the experimental mode. It checks that the destination group remains visible before proceeding and caps attempts. A success return alone is not treated as verified success.

## Limitations and rollback

This is reactive repair, not a WindowManager policy patch. There can be a brief stage switch, and AXAddToStage itself may alter focus or fail. Grouping is modified: native macOS may retain merged groups after the agent is paused or quit. Manually ungroup via the Stage Manager strip if desired. It is not possible to undo all merges automatically in this version. A deliberate sidebar switch and an incidental switch can look identical to the agent; pause first for deliberate switching. Very fast changes, multiple monitors, app windows not represented in the AX strip, and full screen are not supported or not reliable. The agent may misidentify a visible window, so test in Observe first. No guarantee of preventing all displacement or preserving placement/focus. The use of private interfaces is OS-dependent; if data is absent or the active Space cannot be established, no merge is attempted. No SIP changes or injected code are required by this design.

## Development

```sh
./test.sh
```

The pure policy and stability checks run with `test.sh`. On the macOS 27.2 test bench, `AXAddToStage` returned success without moving the displaced windows. Three successive Shift-clicks restored all three Finder windows while keeping System Settings visible. The input probe observed no held Shift modifier between clicks. Recovery can stop early if a restored window covers the strip and the next thumbnail is unavailable. The bounded pointer-reveal retry is experimental and needs live verification with a maximized window; if the group disappears from the AX tree entirely, StageGuard still fails closed.

Files: `Sources/Policy.swift` (pure policy), `Sources/MacStage.swift` (metadata and AX integration), `Sources/main.swift` (agent and menu), `Tests/main.swift`, `build.sh`, `test.sh`, `Info.plist`.

Research references (implementation written independently):
- https://github.com/TheGuyWithoutH/mac-computer-use/blob/main/NOTES.md — reported AXAddToStage action and grouped-thumbnail caveats.
- https://github.com/ninthspace/stagekeeper — documented SkyLight read methods and Stage Manager/window metadata techniques; repository behavior has changed over time.
- https://support.apple.com/guide/mac-help/organize-your-mac-desktop-with-stage-manager-mchl534ba392/mac — native Stage Manager semantics.


### Drag-only diagnostic mode

The opt-in **Drag diagnostic only (no AXAddToStage, one attempt)** mode tests native drag delivery independently of the `AXAddToStage` action. A bounded three-second empty-strip grace preserves the pre-transition baseline while WindowManager's AX strip is transiently absent; if the strip does not return, the agent rebases after stable readings without posting input. It still requires Accessibility for read-only stage/window metadata and exact-thumbnail hit testing; it bypasses only the mutating `AXAddToStage` action. It starts with Observe-like monitoring, records a stable baseline, detects the next eligible stage displacement, and deliberately skips `AXAddToStage`. It waits up to eight seconds for a known destination-stage owner to become foreground, then makes one no-Shift drag attempt after the existing two-second settle delay. It does not reveal the strip or retry. The drag still requires the exact WindowManager thumbnail hit, the system-wide hit to that same AX element, a known destination window under the center drop point, unchanged snapshot and Space, foreground PID pinning, idle keyboard/mouse/scroll state, and event-posting authorization. The passive tagged-event receipt probe remains optional and does not affect whether the drag is attempted. A posted drag receives the existing four-second membership-verification interval. This mode does not call `AXAddToStage` and does not attempt additional group requests after the one drag. It can change native stage membership, window geometry or focus; use only with a disposable test setup. Membership verification is not proof of unchanged geometry, focus or successful visual grouping. Pause or quit to stop the mode. Observe remains the launch default.

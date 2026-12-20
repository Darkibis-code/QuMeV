#!/bin/zsh
# Sets QuMeV as the default handler for image types (or reverts to Preview).
# Usage:
#   ./set_default.sh          — make QuMeV the default image viewer
#   ./set_default.sh revert   — try to revert image handlers to Preview
#                               (macOS 26 refuses this from a script; it then prints manual steps)
set -euo pipefail
cd "$(dirname "$0")"

APP_BUNDLE="/Applications/QuMeV.app"
PREVIEW_BUNDLE="/System/Applications/Preview.app"

if [[ ! -d "$APP_BUNDLE" ]]; then
    echo "QuMeV.app not found at $APP_BUNDLE — install it first (open the DMG from dist/)." >&2
    exit 1
fi

TARGET_APP="$APP_BUNDLE"
MODE="set"
if [[ "${1:-}" == "revert" ]]; then
    TARGET_APP="$PREVIEW_BUNDLE"
    MODE="revert"
fi

LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [[ "$MODE" == "set" ]]; then
    # Register first so LaunchServices knows the app's document types.
    "$LSREGISTER" -f "$APP_BUNDLE" || true
fi

# Uses NSWorkspace.setDefaultApplication (macOS 12+). The older
# LSSetDefaultRoleHandlerForContentType reports success but is silently
# ignored on recent macOS (verified on macOS 26).
TMP_SWIFT="$(mktemp -d)/set_handler.swift"
cat > "$TMP_SWIFT" <<'EOF'
import AppKit
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
let appURL = URL(fileURLWithPath: args[1])
let mode = args[2]

var ids = Set(CGImageSourceCopyTypeIdentifiers() as? [String] ?? [])
ids.formUnion([
    "public.image", "public.jpeg", "public.png", "public.heic", "public.heif",
    "public.tiff", "public.avif", "com.compuserve.gif", "com.microsoft.bmp",
    "org.webmproject.webp",
])
// These types cannot be registered as default handlers by LaunchServices.
ids.subtract(["public.avis", "com.microsoft.cur"])

var ok = 0, failed: [String] = [], skipped = 0
let group = DispatchGroup()
let lock = NSLock()
for id in ids.sorted() {
    // Types the system does not declare (e.g. com.apple.atx) cannot be assigned.
    guard let type = UTType(id), type.isDeclared else { skipped += 1; continue }
    group.enter()
    NSWorkspace.shared.setDefaultApplication(at: appURL, toOpen: type) { error in
        lock.lock()
        if let error { failed.append("\(id): \(error.localizedDescription)") } else { ok += 1 }
        lock.unlock()
        group.leave()
    }
}
while group.wait(timeout: .now()) == .timedOut {
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
}

// Verify: the API is asynchronous and may be refused by the system.
let targetID = Bundle(url: appURL)?.bundleIdentifier?.lowercased()
var mismatched: [String] = []
for id in ids.sorted() {
    guard let type = UTType(id), type.isDeclared else { continue }
    let handler = NSWorkspace.shared.urlForApplication(toOpen: type)
        .flatMap { Bundle(url: $0)?.bundleIdentifier?.lowercased() }
    if handler != targetID { mismatched.append("\(id) -> \(handler ?? "none")") }
}

print("\(mode): \(ok) types -> \(appURL.lastPathComponent), \(failed.count) failed, \(skipped) skipped (undeclared)")
if let first = failed.first { print("  first failure: \(first)") }
if !mismatched.isEmpty {
    print("  not applied: \(mismatched.count) types, e.g. \(mismatched.prefix(3).joined(separator: ", "))")
    if mode == "revert" {
        print("""
          macOS refuses (userCanceledErr) to let a script hand image types to another app.
          Revert manually: Finder → select an image → ⌘I → "Open with" → Preview → "Change All…",
          once per format (JPEG, PNG, HEIC, …).
        """)
    }
    exit(1)
}
EOF

# Note: this script only touches image content types; videos and PDF/ICNS are left alone.
swift "$TMP_SWIFT" "$TARGET_APP" "$MODE" 2>&1 | grep -v -e '^warning:' -e '^<unknown>'
echo "Done ($MODE)."

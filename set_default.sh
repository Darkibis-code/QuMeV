#!/bin/zsh
# Sets QuMeV as the default handler for image types (or reverts to Preview).
# Usage:
#   ./set_default.sh          — make QuMeV the default image viewer
#   ./set_default.sh revert   — revert image handlers back to Preview
set -euo pipefail
cd "$(dirname "$0")"

APP_BUNDLE="/Applications/QuMeV.app"
APP_UTI="com.ibis.qumev"

if [[ ! -d "$APP_BUNDLE" ]]; then
    echo "QuMeV.app not found at $APP_BUNDLE — install it first (open dist/QuMeV-1.0.dmg)." >&2
    exit 1
fi

TARGET_UTI="$APP_UTI"
MODE="set"
if [[ "${1:-}" == "revert" ]]; then
    TARGET_UTI="com.apple.Preview"
    MODE="revert"
fi

TMP_SWIFT="$(mktemp -d)/set_handler.swift"
cat > "$TMP_SWIFT" <<'EOF'
import Foundation
import CoreServices
import ImageIO

let args = CommandLine.arguments
let target = args[1] as CFString
let mode = args[2]

var types = Set(CGImageSourceCopyTypeIdentifiers() as? [String] ?? [])
types.formUnion([
    "public.image", "public.jpeg", "public.png", "public.heic", "public.heif",
    "public.tiff", "public.avif", "com.compuserve.gif", "com.microsoft.bmp",
    "org.webmproject.webp",
])
// These types cannot be registered as default handlers by LaunchServices.
let unsupported: Set<String> = ["public.avis", "com.microsoft.cur"]
types.subtract(unsupported)

var ok = 0, fail = 0
for uti in types.sorted() {
    let status = LSSetDefaultRoleHandlerForContentType(uti as CFString, LSRolesMask.all, target)
    if status == noErr { ok += 1 } else { fail += 1 }
}
print("\(mode): \(ok) types -> \(target), \(fail) failed")
EOF

# Note: this script only touches image content types; videos and PDF/ICNS are left alone.
swift "$TMP_SWIFT" "$TARGET_UTI" "$MODE" 2>&1 | tail -5

LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [[ "$MODE" == "set" ]]; then
    "$LSREGISTER" -f "$APP_BUNDLE" || true
fi
echo "Done ($MODE)."

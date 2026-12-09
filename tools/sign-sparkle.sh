#!/bin/bash
# Sparkle ships its helpers ad-hoc signed. Notarization requires them to carry our
# Developer ID signature with a secure timestamp, so re-sign them inside out and
# refresh the app's seal afterwards.
set -euo pipefail

app="$1"
identity="${2:?usage: sign-sparkle.sh <app> <identity>}"
framework="$app/Contents/Frameworks/Sparkle.framework"

sign() {
    codesign --force --sign "$identity" --timestamp -o runtime "$@"
}

sign "$framework/Versions/B/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$framework/Versions/B/XPCServices/Downloader.xpc"
sign "$framework/Versions/B/Autoupdate"
sign "$framework/Versions/B/Updater.app"
sign "$framework"
codesign --force --sign "$identity" --timestamp -o runtime --preserve-metadata=entitlements "$app"

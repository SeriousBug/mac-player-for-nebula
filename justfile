project := "PlayerForNebula.xcodeproj"
scheme := "PlayerForNebula"
derived := "build"
app_name := "Player for Nebula"

default: run

generate:
    xcodegen generate

build configuration="Debug": generate
    xcodebuild -project {{project}} -scheme {{scheme}} -configuration {{configuration}} -derivedDataPath {{derived}} -destination 'platform=macOS' build

# LaunchServices can reject the launch with error -609 right after the old instance exits.
run configuration="Debug": (build configuration)
    -pkill -x "{{app_name}}"
    while pgrep -x "{{app_name}}" >/dev/null; do sleep 0.1; done
    for i in 1 2 3 4 5; do open "{{derived}}/Build/Products/{{configuration}}/{{app_name}}.app" && exit 0; sleep 0.5; done; exit 1

open: generate
    open {{project}}

clean:
    rm -rf {{derived}} {{project}}

team_id := "63QQLP356Q"
notary_profile := "nebula-notary"
# Set SIGN_IDENTITY to a certificate hash when several certificates share the name.
sign_identity := env("SIGN_IDENTITY", "Developer ID Application")

# Builds a universal Release DMG with an Applications shortcut for drag-and-drop install,
# signed with Developer ID and notarized. Requires notarytool credentials stored under `notary_profile`.
dmg: generate
    xcodebuild -project {{project}} -scheme {{scheme}} -configuration Release -derivedDataPath {{derived}} -destination 'generic/platform=macOS' \
        CODE_SIGN_IDENTITY="{{sign_identity}}" DEVELOPMENT_TEAM={{team_id}} OTHER_CODE_SIGN_FLAGS=--timestamp CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO build
    tools/sign-sparkle.sh "{{derived}}/Build/Products/Release/{{app_name}}.app" "{{sign_identity}}"
    rm -rf {{derived}}/dmg "{{derived}}/{{scheme}}.dmg"
    mkdir -p {{derived}}/dmg
    cp -R "{{derived}}/Build/Products/Release/{{app_name}}.app" {{derived}}/dmg/
    ln -s /Applications {{derived}}/dmg/Applications
    hdiutil create -volname "{{app_name}}" -srcfolder {{derived}}/dmg -fs HFS+ -format UDZO "{{derived}}/{{scheme}}.dmg"
    codesign --sign "{{sign_identity}}" --timestamp "{{derived}}/{{scheme}}.dmg"
    xcrun notarytool submit "{{derived}}/{{scheme}}.dmg" --keychain-profile {{notary_profile}} --wait
    xcrun stapler staple "{{derived}}/{{scheme}}.dmg"

sparkle_key := env("SPARKLE_ED_KEY", ".sparkle/ed_private_key")

# Signs the built DMG with the Sparkle EdDSA key and puts it in docs/appcast.xml.
appcast:
    swift tools/sparkle-tools.swift appcast {{sparkle_key}} docs/appcast.xml "{{derived}}/{{scheme}}.dmg" "{{derived}}/Build/Products/Release/{{app_name}}.app"

# Builds and notarizes the DMG and adds it to the appcast. Commit docs/appcast.xml and
# upload the DMG to a GitHub release, then push so the appcast deploys to GitHub Pages.
release: dmg appcast

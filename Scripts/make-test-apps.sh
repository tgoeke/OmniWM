#!/bin/bash
# Builds the four test applications in .build/test-apps. It starts none of them.
# The names and IDs must match Sources/TestAppCore/TestAppKind.swift.
set -euo pipefail
cd "$(dirname "$0")/.."

read -r -a flags <<< "${SWIFT_FLAGS:-}"
xcrun swift build ${flags[@]+"${flags[@]}"} --product omnipark-testapp
program="$(xcrun swift build ${flags[@]+"${flags[@]}"} --show-bin-path)/omnipark-testapp"

for word in Windows Frozen Fighter Reopener; do
    lower="$(printf '%s' "$word" | tr '[:upper:]' '[:lower:]')"
    name="Omnipark Test $word"
    app=".build/test-apps/$name.app"
    rm -rf "$app"
    mkdir -p "$app/Contents/MacOS"
    cp "$program" "$app/Contents/MacOS/omnipark-test-$lower"
    cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>io.github.tgoeke.omnipark.test-$lower</string>
    <key>CFBundleName</key><string>$name</string>
    <key>CFBundleDisplayName</key><string>$name</string>
    <key>CFBundleExecutable</key><string>omnipark-test-$lower</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>27.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
    plutil -lint -s "$app/Contents/Info.plist"
    codesign --force --sign - "$app" 2>/dev/null || { echo "Could not sign $app" >&2; exit 1; }
    codesign --verify --strict "$app"
    echo "Built $app"
done

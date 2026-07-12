#!/bin/bash
set -e

echo "Building container-gui via SPM..."
swift build -c release --product container-gui --skip-update

echo "Packaging into Container.app..."
APP_DIR=".build/gui-release/Container.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

# Copy executable
BIN_PATH=$(swift build -c release --show-bin-path --skip-update)
cp "$BIN_PATH/container-gui" "$APP_DIR/Contents/MacOS/Container"

# Copy Icon
cp "assets/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"

# Create Info.plist
cat > "$APP_DIR/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Container</string>
    <key>CFBundleIdentifier</key>
    <string>com.apple.container.gui</string>
    <key>CFBundleName</key>
    <string>Container</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon.icns</string>
</dict>
</plist>
EOF

if [ -n "$BUILD_PREMIUM" ]; then
    DMG_PATH="Container-Premium.dmg"
    VOLUME_NAME="Container Premium"
    echo "Creating Premium Edition package: $DMG_PATH..."
else
    DMG_PATH="Container.dmg"
    VOLUME_NAME="Container"
    echo "Creating Community Edition package: $DMG_PATH..."
fi

rm -f "$DMG_PATH"
hdiutil create -volname "$VOLUME_NAME" -srcfolder "$APP_DIR" -ov -format UDZO "$DMG_PATH"

echo "Done! Application package is at $DMG_PATH"


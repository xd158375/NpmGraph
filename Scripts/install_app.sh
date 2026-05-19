#!/usr/bin/env bash
set -euo pipefail

APP_NAME="NpmGraph"
BUNDLE_ID="dev.xuding.NpmGraph"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/.build/app"
APP_DIR="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
ICONSET_DIR="$BUILD_DIR/$APP_NAME.iconset"
INSTALL_DIR="/Applications"

cd "$ROOT_DIR"

echo "Building $APP_NAME release binary..."
swift build -c release --product "$APP_NAME"

BIN_DIR="$(swift build --show-bin-path -c release)"
EXECUTABLE="$BIN_DIR/$APP_NAME"

if [[ ! -x "$EXECUTABLE" ]]; then
  echo "Missing executable: $EXECUTABLE" >&2
  exit 1
fi

rm -rf "$APP_DIR" "$ICONSET_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$ICONSET_DIR"

cp "$EXECUTABLE" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>zh_CN</string>
  <key>CFBundleDisplayName</key>
  <string>$APP_NAME</string>
  <key>CFBundleExecutable</key>
  <string>$APP_NAME</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>$BUNDLE_ID</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>$APP_NAME</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSApplicationCategoryType</key>
  <string>public.app-category.developer-tools</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
PLIST

plutil -lint "$CONTENTS_DIR/Info.plist"

cat > "$BUILD_DIR/GenerateIcon.swift" <<'SWIFT'
import AppKit
import Foundation

let iconset = URL(fileURLWithPath: CommandLine.arguments[1])
let sizes: [(CGFloat, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_512x512@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

func drawLine(_ points: [CGPoint], width: CGFloat) {
    let path = NSBezierPath()
    path.lineWidth = width
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    path.move(to: points[0])
    for point in points.dropFirst() {
        path.line(to: point)
    }
    path.stroke()
}

for (size, filename) in sizes {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()

    let pad = max(2, size / 12)
    let rect = NSRect(x: pad, y: pad, width: size - pad * 2, height: size - pad * 2)
    NSColor(calibratedRed: 0.18, green: 0.52, blue: 0.92, alpha: 1).setFill()
    NSBezierPath(roundedRect: rect, xRadius: size / 5, yRadius: size / 5).fill()

    NSColor.white.withAlphaComponent(0.96).setStroke()
    let width = max(2, size / 18)
    let centerX = size / 2
    let top = size * 0.66
    let mid = size * 0.51
    let bottom = size * 0.34
    let left = size * 0.34
    let right = size * 0.66

    drawLine([
        CGPoint(x: left, y: mid),
        CGPoint(x: centerX, y: top),
        CGPoint(x: right, y: mid),
        CGPoint(x: centerX, y: bottom),
        CGPoint(x: left, y: mid)
    ], width: width)
    drawLine([CGPoint(x: centerX, y: top), CGPoint(x: centerX, y: bottom)], width: width)
    drawLine([
        CGPoint(x: left, y: mid),
        CGPoint(x: centerX, y: mid - size * 0.12),
        CGPoint(x: right, y: mid)
    ], width: width)

    image.unlockFocus()

    guard
        let tiff = image.tiffRepresentation,
        let bitmap = NSBitmapImageRep(data: tiff),
        let png = bitmap.representation(using: .png, properties: [:])
    else {
        fatalError("Unable to render \(filename)")
    }

    try png.write(to: iconset.appendingPathComponent(filename))
}
SWIFT

swift "$BUILD_DIR/GenerateIcon.swift" "$ICONSET_DIR"

iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"

echo "Signing $APP_NAME.app..."
codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict --verbose=2 "$APP_DIR"

echo "Installing $APP_NAME.app to $INSTALL_DIR..."
rm -rf "$INSTALL_DIR/$APP_NAME.app"
cp -R "$APP_DIR" "$INSTALL_DIR/$APP_NAME.app"

echo "Installed: $INSTALL_DIR/$APP_NAME.app"
echo "You can open it from Finder, Launchpad, or with:"
echo "open '$INSTALL_DIR/$APP_NAME.app'"

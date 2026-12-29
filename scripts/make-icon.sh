#!/bin/zsh
# Redraws the app icon and fills Resources/Assets.xcassets/AppIcon.appiconset with every size macOS uses.
set -e
cd "$(dirname "$0")/.."
SET=Resources/Assets.xcassets/AppIcon.appiconset
mkdir -p "$SET"
swift scripts/make-icon.swift "$SET/icon_1024.png"
for px in 16 32 64 128 256 512; do
    sips -z $px $px "$SET/icon_1024.png" --out "$SET/icon_$px.png" >/dev/null
done
cat > "$SET/Contents.json" <<'EOF'
{
  "images" : [
    { "idiom" : "mac", "size" : "16x16", "scale" : "1x", "filename" : "icon_16.png" },
    { "idiom" : "mac", "size" : "16x16", "scale" : "2x", "filename" : "icon_32.png" },
    { "idiom" : "mac", "size" : "32x32", "scale" : "1x", "filename" : "icon_32.png" },
    { "idiom" : "mac", "size" : "32x32", "scale" : "2x", "filename" : "icon_64.png" },
    { "idiom" : "mac", "size" : "128x128", "scale" : "1x", "filename" : "icon_128.png" },
    { "idiom" : "mac", "size" : "128x128", "scale" : "2x", "filename" : "icon_256.png" },
    { "idiom" : "mac", "size" : "256x256", "scale" : "1x", "filename" : "icon_256.png" },
    { "idiom" : "mac", "size" : "256x256", "scale" : "2x", "filename" : "icon_512.png" },
    { "idiom" : "mac", "size" : "512x512", "scale" : "1x", "filename" : "icon_512.png" },
    { "idiom" : "mac", "size" : "512x512", "scale" : "2x", "filename" : "icon_1024.png" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
EOF
printf '{\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n' > Resources/Assets.xcassets/Contents.json
echo "Icon written to $SET"

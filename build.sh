#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="风控.app"
bin="$app/Contents/MacOS"
resources="$app/Contents/Resources"
mkdir -p "$bin" "$resources"
cp Info.plist "$app/Contents/"
objects=$(mktemp -d)
trap 'rm -rf "$objects"' EXIT
icons="$objects/AirControl.iconset"
mkdir "$icons"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Assets/AirControl.png --out "$icons/icon_${size}x${size}.png" >/dev/null
    pixels=$((size * 2))
    sips -z "$pixels" "$pixels" Assets/AirControl.png --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$resources/AirControl.icns"
clang -Wall -c SMC.c -o "$objects/SMC.o"
clang -Wall Helper.c "$objects/SMC.o" -framework IOKit -o "$bin/FanWriter"
swiftc -O -module-cache-path "$objects/cache" -import-objc-header SMC.h \
    main.swift Model.swift Interface.swift Services.swift "$objects/SMC.o" -framework IOKit -o "$bin/AirControl"
codesign --force --sign - "$bin/FanWriter"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"

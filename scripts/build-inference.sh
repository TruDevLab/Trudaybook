#!/bin/bash
# Пакет приложения и виджета остаётся независимым от C API. Для службы
# достаточно CLT и готового среза macOS с уже собранными шейдерами Metal.
set -euo pipefail

app="$1"
identity="$2"
version=b9430
checksum=995b0fcb852a3e58e32bf9b36182b9e3ef8c12bcff61cb4bc32cdbdd64395d09
cache="${HOME}/Library/Caches/TrudaybookInference"
archive="llama-$version-xcframework.zip"
mkdir -p "$cache"
scratch="$(mktemp -d "$cache/build.XXXXXXXX")"
trap 'rm -rf "$scratch"' EXIT

verify() {
    printf '%s  %s\n' "$checksum" "$1" | shasum -a 256 -c -
}

if [[ ! -f "$cache/$archive" ]]; then
    echo "Загружаю библиотеку llama.cpp $version для сборки службы…"
    curl -fLsS --proto '=https' --proto-redir '=https' --retry 2 \
        "https://github.com/ggml-org/llama.cpp/releases/download/$version/$archive" -o "$scratch/$archive"
    verify "$scratch/$archive"
    mv "$scratch/$archive" "$cache/$archive"
else
    verify "$cache/$archive"
fi
slice="build-apple/llama.xcframework/macos-arm64_x86_64"
unzip -q "$cache/$archive" "$slice/llama.framework/*" -d "$scratch"
service="$app/Contents/XPCServices/TrudaybookInference.xpc"
resources="$service/Contents/Resources"
frameworks="$service/Contents/Frameworks"
mkdir -p "$resources" "$frameworks" "$service/Contents/MacOS"
cp Inference/Info.plist "$service/Contents/Info.plist"
cp Inference/llama-LICENSE.txt "$resources/"
arch="$(uname -m)"
swiftc -O -swift-version 5 -target "$arch-apple-macosx15.0" \
    -F "$scratch/$slice" -import-objc-header "$scratch/$slice/llama.framework/Headers/llama.h" \
    -framework llama -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' \
    Sources/Trudaybook/AI/InferenceProtocol.swift Inference/*.swift \
    -o "$service/Contents/MacOS/TrudaybookInference"

# Заголовки и второй архитектурный срез нужны только при сборке.
fw="$frameworks/llama.framework"
mkdir -p "$fw/Versions/A"
cp -R "$scratch/$slice/llama.framework/Versions/A/Resources" "$fw/Versions/A/"
lipo "$scratch/$slice/llama.framework/llama" -thin "$arch" -output "$fw/Versions/A/llama"
ln -s A "$fw/Versions/Current"
ln -s Versions/Current/llama "$fw/llama"
ln -s Versions/Current/Resources "$fw/Resources"
xattr -cr "$service"
codesign --force --sign "$identity" --timestamp=none "$fw"
codesign --force --sign "$identity" --timestamp=none --entitlements Inference/Inference.entitlements "$service"
codesign --verify --deep --strict "$service"

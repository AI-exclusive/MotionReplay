#!/bin/bash
# 在安装 Xcode 的 Mac 上构建未签名 IPA。
# 用法：在 MotionReplay 工程根目录执行 bash tools/build_unsigned_ipa.sh
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "此脚本只能在 macOS 上运行。" >&2
  exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

xcodebuild -version
rm -rf build out Payload

xcodebuild \
  -project MotionReplay.xcodeproj \
  -scheme MotionReplay \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

APP_PATH="$(find build/Build/Products/Release-iphoneos -maxdepth 1 -name 'MotionReplay.app' -print -quit)"
if [[ -z "$APP_PATH" ]]; then
  echo "未找到 MotionReplay.app" >&2
  exit 1
fi

# 用 ad-hoc 签名把能力模板嵌入 IPA，AltStore/SideStore 重签时会按它申请 HealthKit 能力。
codesign --force --sign - --entitlements Config/MotionReplay.entitlements "$APP_PATH"
codesign -d --entitlements :- "$APP_PATH" 2>&1 | grep -q 'com.apple.developer.healthkit'

mkdir -p Payload out
cp -R "$APP_PATH" Payload/MotionReplay.app
zip -qr out/MotionReplay-unsigned.ipa Payload
echo "生成：$ROOT/out/MotionReplay-unsigned.ipa"

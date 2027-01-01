#!/bin/bash
# Build two jailbreak-installable IPAs for iPad mini 1 (A1455, armv7, iOS 9.3.5):
#   1. LegacyGPT v3.0 UI (custom OpenAI-compatible Base URL) inside the official
#      v2.1 armv7+arm64 wrapper.
#   2. AIPadChat compiled from source (armv7, min iOS 6.0, fake-signed with ldid).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$ROOT/work"
DIST="$ROOT/dist"
mkdir -p "$WORK" "$DIST"

section() { printf '\n========== %s ==========\n' "$*"; }

LG_BASE_URL="https://github.com/Phntmdev1/LegacyGPT/releases/download/v2.1/LegacyGPT-2.1-Universal.ipa"
LG_INDEX_URL="https://raw.githubusercontent.com/Phntmdev1/LegacyGPT/main/index.html"
LG_OUT="$DIST/LegacyGPT-3.0-CustomEndpoint-Universal.ipa"

section "1/2 LegacyGPT v3.0 custom-endpoint IPA"
rm -f "$LG_OUT"
curl -fL --retry 5 --retry-delay 3 --connect-timeout 20 --max-time 300 \
  -o "$WORK/LegacyGPT-2.1-Universal.ipa" "$LG_BASE_URL"
ls -l "$WORK/LegacyGPT-2.1-Universal.ipa"
curl -fL --retry 5 --retry-delay 3 --connect-timeout 20 --max-time 120 \
  -o "$WORK/legacygpt-index-v3.html" "$LG_INDEX_URL"
ls -l "$WORK/legacygpt-index-v3.html"
python3 "$ROOT/scripts/patch_legacygpt.py" \
  "$WORK/LegacyGPT-2.1-Universal.ipa" \
  "$WORK/legacygpt-index-v3.html" \
  "$LG_OUT"

section "2/2 AIPadChat from source (armv7, iOS 6.0+)"
rm -rf "$WORK/AIPadChat"
git clone --depth 1 https://github.com/xm6661885/AIPadChat.git "$WORK/AIPadChat"
git -C "$WORK/AIPadChat" log -1 --format='AIPadChat commit: %H %ad %s'

section "2.1 Install ldid"
if ! command -v ldid >/dev/null 2>&1; then
  brew install ldid
fi
command -v ldid || true
ldid 2>&1 | head -3 || true

section "2.2 Fetch theos iPhoneOS10.3.sdk (sparse checkout)"
if [ ! -d "$WORK/sdks/iPhoneOS10.3.sdk" ]; then
  rm -rf "$WORK/sdks"
  git clone --depth 1 --filter=blob:none --sparse https://github.com/theos/sdks.git "$WORK/sdks"
  git -C "$WORK/sdks" sparse-checkout set iPhoneOS10.3.sdk
fi
ls -la "$WORK/sdks/iPhoneOS10.3.sdk" | head -20
ls -l "$WORK/sdks/iPhoneOS10.3.sdk/usr/lib/libobjc.A.tbd" || true
du -sh "$WORK/sdks/iPhoneOS10.3.sdk"

export IOS_SDK="$WORK/sdks/iPhoneOS10.3.sdk"

run_aipadchat_build() {
  (
    cd "$WORK/AIPadChat"
    COPYFILE_DISABLE=1 IOS_SDK="$IOS_SDK" bash ./build-unsigned-ipa.sh
  )
}

section "2.3 Compile with Apple clang"
if ! run_aipadchat_build; then
  section "2.3b Apple clang failed -> retry with Homebrew LLVM clang"
  brew install llvm
  LLVM_PREFIX="$(brew --prefix llvm)"
  export PATH="$LLVM_PREFIX/bin:$PATH"
  clang --version
  run_aipadchat_build
fi

AIPAD_OUT="$DIST/AIPadChat-1.0-armv7-unsigned.ipa"
cp "$WORK/AIPadChat/AIPadChat-unsigned.ipa" "$AIPAD_OUT"
ls -l "$AIPAD_OUT"

section "3/3 Verify artifacts"
VERIFY_TXT="$DIST/verify.txt"
{
  echo "== LegacyGPT IPA =="
  unzip -l "$LG_OUT"
  echo
  echo "== AIPadChat IPA =="
  unzip -l "$AIPAD_OUT"

  rm -rf "$WORK/verify"
  mkdir -p "$WORK/verify/lg" "$WORK/verify/aipad"
  unzip -q "$LG_OUT" -d "$WORK/verify/lg"
  unzip -q "$AIPAD_OUT" -d "$WORK/verify/aipad"

  echo
  echo "--- LegacyGPT payload files ---"
  find "$WORK/verify/lg/Payload" -type f | sed "s#$WORK/verify/lg/##"
  echo "--- LegacyGPT binary architectures ---"
  LG_BIN="$(find "$WORK/verify/lg/Payload" -maxdepth 2 -type f -perm -111 | head -1)"
  echo "binary: $LG_BIN"
  file "$LG_BIN" || true
  otool -l "$LG_BIN" | grep -A4 -E "LC_VERSION_MIN_IPHONEOS|LC_BUILD_VERSION" | head -12 || true
  echo "--- LegacyGPT bundled index.html ---"
  grep -c "customBase" "$WORK/verify/lg/Payload/LegacyGPT.app/index.html" || true

  echo
  echo "--- AIPadChat payload files ---"
  find "$WORK/verify/aipad/Payload" -type f | sed "s#$WORK/verify/aipad/##"
  echo "--- AIPadChat binary architectures ---"
  file "$WORK/verify/aipad/Payload/AIPadChat.app/AIPadChat" || true
  otool -l "$WORK/verify/aipad/Payload/AIPadChat.app/AIPadChat" | grep -A4 -E "LC_VERSION_MIN_IPHONEOS|LC_BUILD_VERSION" | head -12 || true
  echo "--- AIPadChat codesign blobs ---"
  otool -l "$WORK/verify/aipad/Payload/AIPadChat.app/AIPadChat" | grep -B1 -A3 "LC_CODE_SIGNATURE" | head -10 || true
} | tee "$VERIFY_TXT"

section "4/4 SHA256"
(
  cd "$DIST"
  shasum -a 256 LegacyGPT-3.0-CustomEndpoint-Universal.ipa AIPadChat-1.0-armv7-unsigned.ipa | tee SHA256SUMS.txt
)

echo
echo "ALL DONE"

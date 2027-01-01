#!/bin/bash
# Build jailbreak-installable IPAs for iPad mini 1 (A1455, armv7, iOS 9.3.5):
#   1. LegacyGPT 3.0 with native in-app CORS bypass (armv7) - works with custom
#      OpenAI-compatible endpoints even when they do not send Safari-9-friendly CORS.
#   2. AIPadChat compiled from source (armv7, min iOS 6.0, fake-signed with ldid).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$ROOT/work"
DIST="$ROOT/dist"
mkdir -p "$WORK" "$DIST"

section() { printf '\n========== %s ==========\n' "$*"; }

LG_BASE_URL="https://github.com/Phntmdev1/LegacyGPT/releases/download/v2.1/LegacyGPT-2.1-Universal.ipa"
LG_INDEX_URL="https://raw.githubusercontent.com/Phntmdev1/LegacyGPT/main/index.html"
LG_MAIN_URL="https://raw.githubusercontent.com/Phntmdev1/LegacyGPT/main/ios/main.c"

# ---------------------------------------------------------------- dependencies
section "0. Prepare ldid and theos iPhoneOS10.3.sdk"
if ! command -v ldid >/dev/null 2>&1; then
  brew install ldid
fi
command -v ldid || true
ldid 2>&1 | head -3 || true

if [ ! -d "$WORK/sdks/iPhoneOS10.3.sdk" ]; then
  rm -rf "$WORK/sdks"
  git clone --depth 1 --filter=blob:none --sparse https://github.com/theos/sdks.git "$WORK/sdks"
  git -C "$WORK/sdks" sparse-checkout set iPhoneOS10.3.sdk
fi
export IOS_SDK="$WORK/sdks/iPhoneOS10.3.sdk"
ls -l "$IOS_SDK/usr/lib/libobjc.A.tbd"

# Same stub fix the upstream AIPadChat build script performs (adds *_stret symbols).
LIBOBJC="$IOS_SDK/usr/lib/libobjc.A.tbd"
if [ -f "$LIBOBJC" ] && ! grep -q "_objc_msgSend_stret" "$LIBOBJC"; then
  cp "$LIBOBJC" "$LIBOBJC.bak"
  python3 - "$LIBOBJC" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
needle = "_objc_msgSendSuper2_debug, _objc_msgSend_debug,\n                            _objc_msgSend_noarg,"
replace = "_objc_msgSendSuper2_debug, _objc_msgSendSuper_stret,\n                            _objc_msgSend_debug, _objc_msgSend_stret,\n                            _objc_msgSend_stret_debug, _objc_msgSend_noarg,"
if needle not in s:
    raise SystemExit("Could not patch libobjc stub")
p.write_text(s.replace(needle, replace))
PY
fi

# --------------------------------------------------------------- LegacyGPT 3.0
section "1/2 LegacyGPT 3.0 with native CORS bypass (armv7)"
rm -rf "$WORK/lg"
mkdir -p "$WORK/lg"
curl -fL --retry 5 --retry-delay 3 --connect-timeout 20 --max-time 300 \
  -o "$WORK/lg/base.ipa" "$LG_BASE_URL"
curl -fL --retry 5 --retry-delay 3 --connect-timeout 20 --max-time 120 \
  -o "$WORK/lg/index_v3.html" "$LG_INDEX_URL"
curl -fL --retry 5 --retry-delay 3 --connect-timeout 20 --max-time 120 \
  -o "$WORK/lg/main_orig.c" "$LG_MAIN_URL"
ls -l "$WORK/lg"
grep -c "customBase" "$WORK/lg/index_v3.html"

python3 - "$WORK/lg/main_orig.c" "$WORK/lg/main.c" <<'PY'
import sys
src, dst = sys.argv[1], sys.argv[2]
s = open(src, "r", encoding="utf-8").read()
needle = "int main(int argc, char *argv[]) {\n"
if needle not in s:
    raise SystemExit("main() not found in main.c")
s = s.replace(
    needle,
    "extern void lg_register_cors_protocol(void);\n" + needle + "    lg_register_cors_protocol();\n",
    1,
)
open(dst, "w", encoding="utf-8", newline="\n").write(s)
PY
grep -n "lg_register_cors_protocol" "$WORK/lg/main.c"

ARM7_FLAGS="-target armv7-apple-ios6.0 -isysroot $IOS_SDK -miphoneos-version-min=6.0 -fblocks -fobjc-abi-version=2 -Wno-deprecated-declarations"
clang $ARM7_FLAGS -c "$WORK/lg/main.c" -o "$WORK/lg/main.o"
clang $ARM7_FLAGS -fobjc-arc -c "$ROOT/scripts/corsfix.m" -o "$WORK/lg/corsfix.o"
clang $ARM7_FLAGS "$WORK/lg/main.o" "$WORK/lg/corsfix.o" \
  -framework UIKit -framework Foundation -lgcc_s.1 -o "$WORK/lg/LegacyGPT"
file "$WORK/lg/LegacyGPT"
ldid -S "$WORK/lg/LegacyGPT"

LG_OUT="$DIST/LegacyGPT-3.0-CORSBypass-armv7.ipa"
python3 "$ROOT/scripts/pack_legacygpt.py" \
  "$WORK/lg/base.ipa" "$WORK/lg/index_v3.html" "$WORK/lg/LegacyGPT" "$LG_OUT"
ls -l "$LG_OUT"

# ------------------------------------------------------------------ AIPadChat
section "2/2 AIPadChat from source (armv7, iOS 6.0+)"
rm -rf "$WORK/AIPadChat"
git clone --depth 1 https://github.com/xm6661885/AIPadChat.git "$WORK/AIPadChat"
git -C "$WORK/AIPadChat" log -1 --format='AIPadChat commit: %H %ad %s'
(
  cd "$WORK/AIPadChat"
  COPYFILE_DISABLE=1 IOS_SDK="$IOS_SDK" bash ./build-unsigned-ipa.sh
)
AIPAD_OUT="$DIST/AIPadChat-1.0-armv7-unsigned.ipa"
cp "$WORK/AIPadChat/AIPadChat-unsigned.ipa" "$AIPAD_OUT"
ls -l "$AIPAD_OUT"

# -------------------------------------------------------------------- verify
section "3/3 Verify artifacts"
VERIFY_TXT="$DIST/verify.txt"
{
  echo "== LegacyGPT 3.0 CORSBypass IPA =="
  unzip -l "$LG_OUT"
  rm -rf "$WORK/verify"
  mkdir -p "$WORK/verify/lg" "$WORK/verify/aipad"
  unzip -q "$LG_OUT" -d "$WORK/verify/lg"
  unzip -q "$AIPAD_OUT" -d "$WORK/verify/aipad"

  LG_BIN="$WORK/verify/lg/Payload/LegacyGPT.app/LegacyGPT"
  echo "--- LegacyGPT binary ---"
  file "$LG_BIN"
  otool -l "$LG_BIN" | grep -A4 -E "LC_VERSION_MIN_IPHONEOS|LC_BUILD_VERSION" | head -12 || true
  echo "--- LegacyGPT linked libs ---"
  otool -L "$LG_BIN" | head -12 || true
  echo "--- LegacyGPT embedded markers ---"
  strings "$LG_BIN" | grep -E "LGCORSHandled|Access-Control-Allow-Origin|lg_register_cors_protocol" | sort -u || true
  echo "index.html customBase count: $(grep -c customBase "$WORK/verify/lg/Payload/LegacyGPT.app/index.html" || true)"

  echo
  echo "--- AIPadChat binary ---"
  file "$WORK/verify/aipad/Payload/AIPadChat.app/AIPadChat"
  otool -l "$WORK/verify/aipad/Payload/AIPadChat.app/AIPadChat" | grep -A4 -E "LC_VERSION_MIN_IPHONEOS|LC_BUILD_VERSION" | head -12 || true
} | tee "$VERIFY_TXT"

section "4/4 SHA256"
(
  cd "$DIST"
  shasum -a 256 LegacyGPT-3.0-CORSBypass-armv7.ipa AIPadChat-1.0-armv7-unsigned.ipa | tee SHA256SUMS.txt
)

echo
echo "ALL DONE"

#!/bin/bash
# Build jailbreak-installable IPAs for iPad mini 1 (A1455, armv7, iOS 9.3.5):
#   1. LegacyGPT 3.0 with native in-app CORS bypass (armv7)
#   2. AIPadChat Unified 2.3: native Objective-C client (fork of AIPadChat) with
#      streaming, markdown incl. GFM tables, reasoning display, history, images, model list,
#      reasoning effort, 5 themes and 4 font sizes. armv7, min iOS 6.0, ldid fake-signed.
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
  mkdir -p "$WORK/bin"
  if [ "$(uname -m)" = "arm64" ]; then
    LDID_URL="https://github.com/ProcursusTeam/ldid/releases/download/v2.1.5-procursus8/ldid_macosx_arm64"
  else
    LDID_URL="https://github.com/ProcursusTeam/ldid/releases/download/v2.1.5-procursus8/ldid_macosx_x86_64"
  fi
  echo "Downloading prebuilt ldid: $LDID_URL"
  curl -fL --retry 5 --retry-delay 3 --connect-timeout 20 --max-time 180 -o "$WORK/bin/ldid" "$LDID_URL"
  chmod +x "$WORK/bin/ldid"
  export PATH="$WORK/bin:$PATH"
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

ARM7_FLAGS=(-target armv7-apple-ios6.0 -isysroot "$IOS_SDK" -miphoneos-version-min=6.0 -fblocks -fobjc-abi-version=2 -Wno-deprecated-declarations -Wno-objc-method-access)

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

clang "${ARM7_FLAGS[@]}" -c "$WORK/lg/main.c" -o "$WORK/lg/main.o"
clang "${ARM7_FLAGS[@]}" -fobjc-arc -c "$ROOT/scripts/corsfix.m" -o "$WORK/lg/corsfix.o"
clang "${ARM7_FLAGS[@]}" "$WORK/lg/main.o" "$WORK/lg/corsfix.o" \
  -framework UIKit -framework Foundation -lgcc_s.1 -o "$WORK/lg/LegacyGPT"
file "$WORK/lg/LegacyGPT"
ldid -S "$WORK/lg/LegacyGPT"

LG_OUT="$DIST/LegacyGPT-3.0-CORSBypass-armv7.ipa"
python3 "$ROOT/scripts/pack_legacygpt.py" \
  "$WORK/lg/base.ipa" "$WORK/lg/index_v3.html" "$WORK/lg/LegacyGPT" "$LG_OUT"
ls -l "$LG_OUT"

# ----------------------------------------------------- AIPadChat Unified 2.3
section "2/2 AIPadChat Unified 2.3 from source (armv7, iOS 6.0+)"
UNIFIED_DIR="$ROOT/unified"
SRC_DIR="$UNIFIED_DIR/AIPadChat"
rm -rf "$WORK/unified"
UB="$WORK/unified"
mkdir -p "$UB/obj" "$UB/Payload/AIPadChat.app"
APP="$UB/Payload/AIPadChat.app"

for src in "$SRC_DIR"/*.m; do
  obj="$UB/obj/$(basename "${src%.m}").o"
  echo "CC $(basename "$src")"
  clang "${ARM7_FLAGS[@]}" -I"$SRC_DIR" -c "$src" -o "$obj"
done

clang "${ARM7_FLAGS[@]}" "$UB"/obj/*.o \
  -framework UIKit -framework Foundation -framework CoreGraphics -framework QuartzCore \
  -lgcc_s.1 -o "$APP/AIPadChat"
file "$APP/AIPadChat"
ldid -S "$APP/AIPadChat"

cp "$UNIFIED_DIR/Info.plist" "$APP/Info.plist"
printf 'APPL????' > "$APP/PkgInfo"

# App icon: resize the 1024x1024 master with sips if present.
ICON_MASTER="$UNIFIED_DIR/Assets/Icon-1024.png"
if [ -f "$ICON_MASTER" ]; then
  mk() { sips -z "$2" "$2" "$ICON_MASTER" --out "$APP/$1" >/dev/null; }
  mk Icon-29.png 29
  mk Icon-29@2x.png 58
  mk Icon-40.png 40
  mk Icon-40@2x.png 80
  mk Icon-57.png 57
  mk Icon-57@2x.png 114
  mk Icon-60.png 60
  mk Icon-60@2x.png 120
  mk Icon-72.png 72
  mk Icon-72@2x.png 144
  mk Icon-76.png 76
  mk Icon-76@2x.png 152
  ls -l "$APP"/Icon-*.png
else
  echo "WARN: no icon master at $ICON_MASTER"
fi

UNIFIED_OUT="$DIST/AIPadChat-Unified-2.3-armv7.ipa"
(cd "$UB" && COPYFILE_DISABLE=1 zip -qry "$UNIFIED_OUT" Payload)
ls -l "$UNIFIED_OUT"

# Optional armv7 screen-capture helper used only for on-device SSH testing.
if [ -f "$ROOT/tools/screenshot.m" ]; then
  if clang "${ARM7_FLAGS[@]}" "$ROOT/tools/screenshot.m" -framework UIKit -framework Foundation -framework CoreGraphics -o "$DIST/screenshot-armv7" 2>"$WORK/screenshot_build.log"; then
    ldid -S "$DIST/screenshot-armv7" || true
    echo "screenshot helper: $(ls -l "$DIST/screenshot-armv7")"
  else
    echo "WARN: screenshot helper failed to build (non-fatal)"
    cat "$WORK/screenshot_build.log" || true
  fi
fi

# -------------------------------------------------------------------- verify
section "3/3 Verify artifacts"
VERIFY_TXT="$DIST/verify.txt"
{
  echo "== LegacyGPT 3.0 CORSBypass IPA =="
  unzip -l "$LG_OUT"
  rm -rf "$WORK/verify"
  mkdir -p "$WORK/verify/lg" "$WORK/verify/unified"
  unzip -q "$LG_OUT" -d "$WORK/verify/lg"
  unzip -q "$UNIFIED_OUT" -d "$WORK/verify/unified"

  LG_BIN="$WORK/verify/lg/Payload/LegacyGPT.app/LegacyGPT"
  echo "--- LegacyGPT binary ---"
  file "$LG_BIN"
  otool -l "$LG_BIN" | grep -A4 -E "LC_VERSION_MIN_IPHONEOS|LC_BUILD_VERSION" | head -12 || true
  echo "--- LegacyGPT embedded markers ---"
  strings "$LG_BIN" | grep -E "LGCORSHandled|Access-Control-Allow-Origin|lg_register_cors_protocol" | sort -u || true

  echo
  echo "== AIPadChat Unified 2.3 IPA =="
  unzip -l "$UNIFIED_OUT"
  UBIN="$WORK/verify/unified/Payload/AIPadChat.app/AIPadChat"
  echo "--- Unified binary ---"
  file "$UBIN"
  otool -l "$UBIN" | grep -A4 -E "LC_VERSION_MIN_IPHONEOS|LC_BUILD_VERSION" | head -12 || true
  echo "--- Unified embedded markers ---"
  strings "$UBIN" | grep -E "思考过程|正在输出|AITheme|AIMarkdown|刷新模型列表|重新生成|AIModelsCacheByBase|AIMDTable|AIMDBlock|工具结果|调用工具|calculate|web_search|web_fetch" | sort -u | head -20 || true
  echo "--- Info.plist ---"
  plutil -p "$WORK/verify/unified/Payload/AIPadChat.app/Info.plist" | grep -E "CFBundleIdentifier|CFBundleShortVersionString|CFBundleVersion|MinimumOSVersion|UIViewControllerBasedStatusBarAppearance" || true
} | tee "$VERIFY_TXT"

section "4/4 SHA256"
(
  cd "$DIST"
  shasum -a 256 LegacyGPT-3.0-CORSBypass-armv7.ipa AIPadChat-Unified-2.3-armv7.ipa | tee SHA256SUMS.txt
)

echo
echo "ALL DONE"

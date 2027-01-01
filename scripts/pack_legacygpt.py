#!/usr/bin/env python3
"""Repack LegacyGPT with a freshly compiled armv7 wrapper (with in-app CORS bypass)
and the v3.0 web UI.

Usage: pack_legacygpt.py <official-v2.1.ipa> <v3-index.html> <new-LegacyGPT-binary> <output.ipa>
"""
import plistlib
import sys
import zipfile


def main() -> int:
    if len(sys.argv) != 5:
        print(__doc__)
        return 2
    src, new_index, new_bin, dst = sys.argv[1:5]

    with open(new_index, "rb") as f:
        index_data = f.read()
    with open(new_bin, "rb") as f:
        bin_data = f.read()

    if b"customBase" not in index_data:
        print("ERROR: new index.html does not contain 'customBase' (not v3.0 UI?)")
        return 1
    if len(bin_data) < 8 or bin_data[:4] not in (b"\xce\xfa\xed\xfe", b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe"):
        print("ERROR: new binary is not a Mach-O file")
        return 1

    with zipfile.ZipFile(src) as zin:
        names = zin.namelist()
        targets_index = [n for n in names if n.startswith("Payload/") and n.endswith(".app/index.html")]
        targets_bin = [n for n in names if n.startswith("Payload/") and n.endswith(".app/LegacyGPT")]
        targets_info = [n for n in names if n.startswith("Payload/") and n.endswith(".app/Info.plist")]
        if len(targets_index) != 1 or len(targets_bin) != 1 or len(targets_info) != 1:
            print(f"ERROR: unexpected IPA layout: index={targets_index} bin={targets_bin} info={targets_info}")
            return 1
        t_index, t_bin, t_info = targets_index[0], targets_bin[0], targets_info[0]
        print(f"replacing {t_bin} ({len(bin_data)} bytes), {t_index} ({len(index_data)} bytes)")

        with zipfile.ZipFile(dst, "w") as zout:
            for info in zin.infolist():
                data = zin.read(info.filename)
                if info.filename == t_index:
                    data = index_data
                elif info.filename == t_bin:
                    data = bin_data
                elif info.filename == t_info:
                    p = plistlib.loads(data)
                    p["CFBundleShortVersionString"] = "3.0"
                    p["CFBundleVersion"] = "30"
                    data = plistlib.dumps(p, fmt=plistlib.FMT_BINARY)
                zi = zipfile.ZipInfo(info.filename, date_time=info.date_time)
                zi.compress_type = info.compress_type
                zi.external_attr = info.external_attr
                zi.internal_attr = info.internal_attr
                zi.create_system = info.create_system
                zi.flag_bits = info.flag_bits & ~0x08
                if info.filename == t_bin:
                    zi.external_attr = 0o100755 << 16
                zout.writestr(zi, data)

    with zipfile.ZipFile(dst) as z:
        bad = z.testzip()
        if bad is not None:
            print(f"ERROR: corrupted zip entry: {bad}")
            return 1
        print("repacked IPA:")
        for i in z.infolist():
            print(f"  {i.file_size:>8}  {i.filename}")
        p = plistlib.loads(z.read(t_info))
        for k in ("CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion",
                  "MinimumOSVersion", "UIDeviceFamily", "CFBundleExecutable"):
            print(f"  {k} = {p.get(k)}")
        bundled_bin = z.read(t_bin)
        print(f"binary size={len(bundled_bin)} magic={bundled_bin[:4].hex()} "
              f"has_corsfix={b'LGCORSHandled' in bundled_bin}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

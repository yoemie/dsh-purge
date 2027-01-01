#!/usr/bin/env python3
"""Replace the bundled index.html inside a LegacyGPT .ipa with the v3.0 one.

Usage: patch_legacygpt.py <original.ipa> <new_index.html> <output.ipa>
"""
import plistlib
import sys
import zipfile


def main() -> int:
    if len(sys.argv) != 4:
        print(__doc__)
        return 2
    src, new_index, dst = sys.argv[1:4]

    with open(new_index, "rb") as f:
        index_data = f.read()
    if b"customBase" not in index_data:
        print("ERROR: new index.html does not contain 'customBase' (not the v3.0 custom-endpoint UI?)")
        return 1

    with zipfile.ZipFile(src) as zin:
        names = zin.namelist()
        targets = [n for n in names if n.startswith("Payload/") and n.endswith(".app/index.html")]
        print("original IPA entries:")
        for i in zin.infolist():
            print(f"  {i.file_size:>8}  {i.filename}")
        if len(targets) != 1:
            print(f"ERROR: expected exactly one Payload/*.app/index.html, got: {targets}")
            return 1
        target = targets[0]
        print(f"target entry: {target}")

        with zipfile.ZipFile(dst, "w") as zout:
            for info in zin.infolist():
                data = zin.read(info.filename)
                if info.filename == target:
                    print(f"replacing {info.filename}: {len(data)} bytes -> {len(index_data)} bytes")
                    data = index_data
                zi = zipfile.ZipInfo(info.filename, date_time=info.date_time)
                zi.compress_type = info.compress_type
                zi.external_attr = info.external_attr
                zi.internal_attr = info.internal_attr
                zi.create_system = info.create_system
                zi.flag_bits = info.flag_bits & ~0x08
                zout.writestr(zi, data)

    with zipfile.ZipFile(dst) as z:
        bad = z.testzip()
        if bad is not None:
            print(f"ERROR: corrupted zip entry: {bad}")
            return 1
        print("repacked IPA entries:")
        for i in z.infolist():
            print(f"  {i.file_size:>8}  {i.filename}")
        ip = [n for n in z.namelist() if n.startswith("Payload/") and n.endswith(".app/Info.plist")]
        if ip:
            p = plistlib.loads(z.read(ip[0]))
            for k in ("CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion",
                      "MinimumOSVersion", "UIDeviceFamily", "CFBundleExecutable"):
                print(f"  {k} = {p.get(k)}")
        bundled = z.read(target)
        print(f"bundled index.html size={len(bundled)} has_customBase={b'customBase' in bundled} "
              f"has_v3_marker={b'LegacyGPT 3.0' in bundled}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

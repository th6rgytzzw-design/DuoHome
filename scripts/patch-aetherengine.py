#!/usr/bin/env python3
"""Small edits that let AetherEngine compile with Xcode 26.

AetherEngine supports Xcode 27. Xcode 26's Swift gives up on a few long expressions ("unable to
type-check this expression in reasonable time") or takes safe ones for data races, so they're written
out here in smaller steps. Nothing about how it plays changes. When a new AetherEngine version doesn't contain the old text, that edit is
skipped, and the build itself says whether it's still needed.

Usage: patch-aetherengine.py <AetherEngine checkout>
"""
import os
import stat
import sys

EDITS = [
    # A benchmark's made-up video packet. The app never runs it.
    ("Sources/AetherEngine/Diagnostics/PerFrameBenchmark.swift",
     """        return nals.flatMap { nal in
            [UInt8(nal.count >> 24 & 0xFF), UInt8(nal.count >> 16 & 0xFF), UInt8(nal.count >> 8 & 0xFF),
             UInt8(nal.count & 0xFF)] + nal
        }
""",
     """        var packet: [UInt8] = []
        for nal in nals {
            let size = UInt32(nal.count)
            packet.append(UInt8(truncatingIfNeeded: size >> 24))
            packet.append(UInt8(truncatingIfNeeded: size >> 16))
            packet.append(UInt8(truncatingIfNeeded: size >> 8))
            packet.append(UInt8(truncatingIfNeeded: size))
            packet.append(contentsOf: nal)
        }
        return packet
"""),
    # The same benchmark's median, which Xcode 26 takes for a data race.
    ("Sources/AetherEngine/Diagnostics/PerFrameBenchmark.swift",
     """            let sorted = steps.map { $0[keyPath: key] }.sorted()
""",
     """            var sorted: [Double] = []
            for step in steps { sorted.append(step[keyPath: key]) }
            sorted.sort()
"""),
]


def main() -> None:
    root = sys.argv[1]
    for name, old, new in EDITS:
        path = os.path.join(root, name)
        if not os.path.exists(path):
            print(f"AetherEngine: {name} isn't there, skipped")
            continue
        with open(path, encoding="utf-8") as file:
            text = file.read()
        if new in text:
            print(f"AetherEngine: {name} already edited")
        elif text.count(old) == 1:
            # Package checkouts are read-only.
            os.chmod(path, os.stat(path).st_mode | stat.S_IWUSR)
            with open(path, "w", encoding="utf-8") as file:
                file.write(text.replace(old, new))
            print(f"AetherEngine: edited {name}")
        else:
            print(f"AetherEngine: {name} has changed, skipped")


main()

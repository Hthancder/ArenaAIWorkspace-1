#!/usr/bin/env python3
"""Extract the WoL logic from firmware/wol/wol.cpp for host tests.

The tests must run the code that ships, so the pure functions are lifted out of
the module rather than copied: parseMac, buildMagicPacket, currentBroadcast and
sendMagicPacket contain no display or menu calls and compile on a host.
"""
import sys, pathlib

src_path = pathlib.Path(sys.argv[1]) / "src/modules/wol/wol.cpp"
src = src_path.read_text()

START = "bool parseMac("
END = "namespace {\n\nstruct WolHost"
try:
    a = src.index(START)
    b = src.index(END, a)
except ValueError as exc:  # pragma: no cover
    sys.exit(f"prepare.py: cannot locate the WoL logic in wol.cpp ({exc})")

logic = src[a:b]
for required in ("buildMagicPacket", "currentBroadcast", "sendMagicPacket"):
    if required not in logic:
        sys.exit(f"prepare.py: extracted region is missing {required}")

pathlib.Path("logic.inc").write_text(logic)
print(f"extracted WoL logic ({len(logic)} B)")

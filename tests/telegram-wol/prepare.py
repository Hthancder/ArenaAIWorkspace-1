#!/usr/bin/env python3
"""Extract the Telegram command parsing from firmware/wol/telegram_wol.cpp.

Only the radio-free helpers are lifted out: parseCommand, extractMacArgument and
isAllowedChat. They decide what the bot obeys, so they are the part worth
testing without a network.
"""
import sys, pathlib

src_path = pathlib.Path(sys.argv[1]) / "src/modules/wol/telegram_wol.cpp"
src = src_path.read_text()

START = '/** Extract the "/command" token'
END = "// ---------------------------------------------------------------------------\n// Telegram I/O"
try:
    a = src.index(START)
    b = src.index(END, a)
except ValueError as exc:  # pragma: no cover
    sys.exit(f"prepare.py: cannot locate the command parsing in telegram_wol.cpp ({exc})")

logic = src[a:b]
for required in ("parseCommand", "extractMacArgument", "isAllowedChat"):
    if f"void {required}" not in logic and f"bool {required}" not in logic:
        sys.exit(f"prepare.py: extracted region is missing {required}")

# The PEM must still be the real GoDaddy G2 root: a placeholder would compile but
# fail every handshake at runtime.
full = src
if "Go Daddy Root Certificate Authority - G2" not in full:
    sys.exit("prepare.py: the embedded CA is not the GoDaddy G2 root")
if 'R"CERT(' not in full:
    sys.exit("prepare.py: the CA is not embedded as a raw string literal")

# The start-up gate decides whether the bot may run and, when it may not, which
# reason the user is shown. It is pure arithmetic on two inputs, so it is tested
# on the host instead of on hardware that may or may not be short of RAM.
gate_start = src.index("StartResult precheck(")
gate_end = src.index("StartResult startDetailed(", gate_start)
precheck = src[gate_start:gate_end]
for required in ("kStartNoCredentials", "kStartLowRam", "kMinInternalHeap"):
    if required not in precheck:
        sys.exit(f"prepare.py: precheck() is missing {required}")

# startDetailed() must actually go through precheck(); otherwise the tested code
# and the shipped code can drift apart.
start_from = src.index("StartResult startDetailed(")
start_body = src[start_from:src.index("\n}\n", start_from)]
if "precheck(" not in start_body:
    sys.exit("prepare.py: startDetailed() no longer calls precheck()")

# The test mirrors the enum and the threshold because the header pulls in
# Arduino. Prove the mirror still matches the real header, or the test would
# happily pass while the firmware refused for a different threshold.
header = (pathlib.Path(sys.argv[1]) / "src/modules/wol/telegram_wol.h").read_text()
if "kMinInternalHeap = 48000;" not in header:
    sys.exit("prepare.py: kMinInternalHeap changed; update the mirror in test.cpp")
if "kStartTaskFailed," not in header or "kStartLowRam," not in header:
    sys.exit("prepare.py: StartResult changed; update the mirror in test.cpp")

# httpBody() turns the raw HTTP message into the JSON Telegram actually meant to
# send. Without it both the poll parser and the offsets saw headers and chunk
# sizes, so the bot ran and answered nothing. Pure string work -> host testable.
hb_start = src.index("String httpBody(const String &raw)")
# Stop at the first function after httpBody(): the connect diagnostics and the
# clock sync live further down and are hardware-bound. Slicing to httpsRequest()
# would drag them in and make this host test uncompilable.
hb_end = src.index("\n}\n", hb_start) + 3
http_body = src[hb_start:hb_end]
if "chunked" not in http_body:
    sys.exit("prepare.py: httpBody() no longer handles chunked encoding")
if '"\\r\\n\\r\\n"' not in http_body:
    sys.exit("prepare.py: httpBody() no longer splits headers from body")

# httpsRequest() must still recover a wrapped body through it, otherwise the
# tested helper is dead code and the test proves nothing about the firmware.
req_from = src.index("bool httpsRequest(")
req_body = src[req_from:src.index("\n}\n", req_from)]
if "httpBody(responseOut)" not in req_body:
    sys.exit("prepare.py: httpsRequest() no longer recovers a wrapped body via httpBody()")
# The transport itself must be HTTPClient's, not a hand-rolled socket read.
if "HTTPClient http" not in req_body or "http.POST(" not in req_body:
    sys.exit("prepare.py: httpsRequest() no longer delegates to HTTPClient")

logic += "\n" + precheck + "\n" + http_body
pathlib.Path("logic.inc").write_text(logic)
print(f"extracted command parsing ({len(logic)} B)")

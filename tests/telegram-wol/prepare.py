#!/usr/bin/env python3
"""Extract the pure Telegram helpers from either this repo or a Bruce checkout."""
import pathlib
import sys

root = pathlib.Path(sys.argv[1]).resolve()
source_candidates = [
    root / "src/modules/wol/telegram_wol.cpp",
    root / "firmware/wol/telegram_wol.cpp",
    root / "telegram_wol.cpp",
]
src_path = next((p for p in source_candidates if p.is_file()), None)
if src_path is None:
    sys.exit(f"prepare.py: telegram_wol.cpp not found under {root}")
src = src_path.read_text()

START = '/** Extract the "/command" token'
END = "// ---------------------------------------------------------------------------\n// Telegram I/O"
try:
    a = src.index(START)
    b = src.index(END, a)
except ValueError as exc:
    sys.exit(f"prepare.py: cannot locate command parsing in telegram_wol.cpp ({exc})")
logic = src[a:b]
for required in ("parseCommand", "extractMacArgument", "isAllowedChat"):
    if f"void {required}" not in logic and f"bool {required}" not in logic:
        sys.exit(f"prepare.py: extracted region is missing {required}")

if "Go Daddy Root Certificate Authority - G2" not in src or 'R"CERT(' not in src:
    sys.exit("prepare.py: the embedded GoDaddy G2 CA is missing")

try:
    hb_start = src.index("String httpBody(const String &raw)")
    hb_end = src.index("\n}\n", hb_start) + 3
except ValueError as exc:
    sys.exit(f"prepare.py: cannot locate httpBody() ({exc})")
http_body = src[hb_start:hb_end]
if "chunked" not in http_body or '"\\r\\n\\r\\n"' not in http_body:
    sys.exit("prepare.py: httpBody() no longer handles HTTP framing")
req_from = src.index("bool httpsRequest(")
req_end = src.index("\n}\n", req_from) + 3
request = src[req_from:req_end]
if "HTTPClient http" not in request or "http.POST(" not in request:
    sys.exit("prepare.py: Telegram transport must use HTTPClient")
if "http.getString()" not in request or "http.end()" not in request:
    sys.exit("prepare.py: HTTP response body is not collected/closed correctly")
if "http.setBufferSize(" in request:
    sys.exit("prepare.py: HTTPClient::setBufferSize is unavailable in the pinned ESP32 core")
if "http.setReuse(false)" not in request:
    sys.exit("prepare.py: Telegram HTTPClient must not retain keep-alive buffers")
if "client.read()" in request or "while (client.connected()" in request:
    sys.exit("prepare.py: raw socket read loop reintroduced the FIN/buffer race")
refused_at = request.find("if (code == HTTPC_ERROR_CONNECTION_REFUSED)")
refused_branch = request[refused_at:] if refused_at >= 0 else ""
refused_branch = refused_branch[:refused_branch.find("} else if")]
if refused_at >= 0 and "diagnoseConnectFailure(kHost)" not in refused_branch:
    sys.exit("prepare.py: generic secure connect failure is mislabeled as a TCP refusal")
header_candidates = [
    src_path.with_suffix(".h"),
    src_path.parent / "telegram_wol.h",
]
header_path = next((p for p in header_candidates if p.is_file()), None)
if header_path is None:
    sys.exit("prepare.py: telegram_wol.h not found")
header = header_path.read_text()
if "kReadTimeoutSeconds = kPollSeconds + 20;" not in header:
    sys.exit("prepare.py: long-poll read timeout must exceed the poll window")
if "setTimeout(kReadTimeoutSeconds)" not in request:
    sys.exit("prepare.py: transport does not use the long-poll read timeout")

logic += "\n" + http_body

# Retain the start-gate regression coverage when testing the full Bruce checkout.
# The small standalone module in this repository does not expose this newer API.
if "StartResult precheck(" in src:
    try:
        gate_start = src.index("StartResult precheck(")
        gate_end = src.index("StartResult startDetailed(", gate_start)
        precheck = src[gate_start:gate_end]
    except ValueError as exc:
        sys.exit(f"prepare.py: start precheck integration is incomplete ({exc})")
    if "kMinInternalHeap = 48000;" not in header:
        sys.exit("prepare.py: unexpected internal-heap threshold; update host test mirror")
    if "kStartTaskFailed," not in header or "kStartLowRam," not in header:
        sys.exit("prepare.py: StartResult enum differs from the host test mirror")
    logic += (
        "\n#define TEST_HAS_START_PRECHECK 1\n"
        "enum StartResult : uint8_t { kStartOk = 0, kStartNoCredentials, "
        "kStartLowRam, kStartTaskFailed };\n"
        "constexpr uint32_t kMinInternalHeap = 48000;\n"
        + precheck
    )
pathlib.Path("logic.inc").write_text(logic)
print(f"extracted command and response parsing helpers ({len(logic)} B) from {src_path}")

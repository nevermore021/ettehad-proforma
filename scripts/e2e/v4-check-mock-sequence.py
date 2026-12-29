#!/usr/bin/env python3
"""Assert the V4 scan E2E mock-upstream request sequence.

The mock request log (JSONL, one object per upstream call) is produced by
scripts/e2e/azin-e2e-mock-ai.php from the REAL WordPress gateway's calls:

    primary deepseek-v4.1-flash -> HTTP 500   (scripted outage, gateway failover)
    fallback glm-5.4            -> HTTP 200   (degraded invoice JSON)
    verifier gemini-4-argon     -> HTTP 200   (mirrors degraded JSON -> agreed)
    primary deepseek-v4.1-flash -> HTTP 200   (clean invoice JSON, no verifier)
  [ alternate glm-5.3-flash     -> HTTP 200   (clean JSON, non-primary -> verify)
    verifier gemini-4-argon     -> HTTP 200 ] (mirrors clean JSON -> agreed)

It also checks that every upstream request carried the real forwarded image,
the dummy bearer key, no OpenCode session/thinking fields (loopback ->
openai_compatible), no OCR text (vision-first), and that the real gateway
system prompt/token budget were used (so these are genuine gateway calls, not
hand-written curl probes).

This script only analyses the mock log. It does not prove model accuracy:
model responses are deterministic stubs; real OpenCode Go calls are covered by
separate live probes/benchmarks.
"""

import argparse
import json
import sys


PRIMARY = "deepseek-v4.1-flash"
FALLBACK = "glm-5.4"
VERIFIER = "gemini-4-argon"
ALTERNATE = "glm-5.3-flash"


def load_log(path):
    entries = []
    with open(path, encoding="utf-8") as handle:
        for line_no, line in enumerate(handle, start=1):
            line = line.strip()
            if not line:
                continue
            try:
                entries.append(json.loads(line))
            except json.JSONDecodeError as exc:
                raise SystemExit(f"{path}:{line_no}: invalid JSON: {exc}")
    return entries


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", help="mock-ai-requests.jsonl")
    parser.add_argument(
        "--alternate",
        dest="alternate",
        action="store_true",
        default=True,
        help="expect the optional 'try another model' calls (default)",
    )
    parser.add_argument(
        "--no-alternate",
        dest="alternate",
        action="store_false",
        help="do not expect the glm-5.3-flash/verifier calls",
    )
    parser.add_argument("--primary", default=PRIMARY)
    parser.add_argument("--fallback", default=FALLBACK)
    parser.add_argument("--verifier", default=VERIFIER)
    parser.add_argument("--alternate-model", default=ALTERNATE)
    parser.add_argument(
        "--min-system-chars",
        type=int,
        default=500,
        help="minimum real-gateway system prompt length (default 500)",
    )
    parser.add_argument("--report", help="optional path for the text report")
    args = parser.parse_args()

    entries = load_log(args.log)
    checks = []

    def check(name, condition, detail=""):
        checks.append((name, bool(condition), detail))

    expected = [
        (args.primary, 500),
        (args.fallback, 200),
        (args.verifier, 200),
        (args.primary, 200),
    ]
    if args.alternate:
        expected += [(args.alternate_model, 200), (args.verifier, 200)]

    actual = [(e.get("model"), e.get("http_status")) for e in entries]
    check(
        "upstream call sequence (model, HTTP status)",
        actual == expected,
        f"expected={expected} actual={actual}",
    )
    check("request count", len(entries) == len(expected), f"{len(entries)} != {len(expected)}")

    for idx, entry in enumerate(entries, start=1):
        prefix = f"req#{idx} ({entry.get('model')})"
        check(f"{prefix}: method/path is chat completions POST",
              entry.get("method") == "POST"
              and str(entry.get("path", "")).endswith("/chat/completions"),
              f"{entry.get('method')} {entry.get('path')}")
        check(f"{prefix}: JSON content type",
              "application/json" in str(entry.get("content_type", "")),
              str(entry.get("content_type")))
        check(f"{prefix}: image attached (data URI decoded by mock)",
              entry.get("has_image") is True
              and entry.get("image_mime") in ("image/jpeg", "image/png", "image/webp", "image/gif")
              and int(entry.get("image_bytes") or 0) > 1000,
              f"mime={entry.get('image_mime')} bytes={entry.get('image_bytes')} sha={entry.get('image_sha256_12')}")
        check(f"{prefix}: dummy bearer key present, no OpenCode headers/thinking",
              entry.get("auth_bearer_present") is True
              and entry.get("has_opencode_session") is False
              and entry.get("has_thinking_field") is False)
        check(f"{prefix}: vision-first (no OCR text sent)",
              entry.get("has_ocr_text") is False,
              str(entry.get("has_ocr_text")))
        check(f"{prefix}: real gateway system prompt (chars >= {args.min_system_chars})",
              int(entry.get("system_prompt_chars") or 0) >= args.min_system_chars
              and int(entry.get("max_tokens") or 0) >= 1000,
              f"system_chars={entry.get('system_prompt_chars')} max_tokens={entry.get('max_tokens')}")

    if len(entries) == len(expected):
        images = {e.get("image_sha256_12") for e in entries}
        check("all upstream calls forwarded the same image",
              len(images) == 1 and all(images), str(images))
        check("every successful (HTTP 200) upstream call returned 4 items",
              all(int(e.get("response_items") or 0) == 4 for e in entries
                  if e.get("http_status") == 200),
              str([(e.get("http_status"), e.get("response_items")) for e in entries]))
        check("degraded fallback + its verifier have identical content",
              entries[1].get("content_sha256_12") == entries[2].get("content_sha256_12")
              and entries[1].get("content_sha256_12") != "",
              f"{entries[1].get('content_sha256_12')} vs {entries[2].get('content_sha256_12')}")
        check("clean primary content differs from degraded fallback content",
              entries[3].get("content_sha256_12") != entries[1].get("content_sha256_12"),
              f"{entries[3].get('content_sha256_12')} vs {entries[1].get('content_sha256_12')}")
        check("fallback content is degraded (confidence 0.71, needs_review true)",
              entries[1].get("response_confidence") == 0.71
              and entries[1].get("response_needs_review") is True,
              f"{entries[1].get('response_confidence')}/{entries[1].get('response_needs_review')}")
        check("clean content is clean (confidence 0.96, needs_review false)",
              entries[3].get("response_confidence") == 0.96
              and entries[3].get("response_needs_review") is False,
              f"{entries[3].get('response_confidence')}/{entries[3].get('response_needs_review')}")
        expected_verifiers = 2 if args.alternate else 1
        check(
            "primary called twice (1 failure + 1 clean), "
            f"verifier called {expected_verifiers}x, fallback once",
              sum(1 for e in entries if e.get("model") == args.primary) == 2
              and sum(1 for e in entries if e.get("model") == args.verifier) == expected_verifiers
              and sum(1 for e in entries if e.get("model") == args.fallback) == 1,
              str([(e.get("model"), e.get("scenario")) for e in entries]))
        check("verifier calls are identified as role_kind=verifier",
              entries[2].get("role_kind") == "verifier"
              and (not args.alternate or entries[5].get("role_kind") == "verifier"),
              str([e.get("role_kind") for e in entries]))
        if args.alternate:
            check("alternate model content is clean and identical to clean primary",
                  entries[4].get("content_sha256_12") == entries[3].get("content_sha256_12"),
                  f"{entries[4].get('content_sha256_12')} vs {entries[3].get('content_sha256_12')}")
            check("verifier after alternate mirrors clean content",
                  entries[5].get("content_sha256_12") == entries[3].get("content_sha256_12"),
                  f"{entries[5].get('content_sha256_12')} vs {entries[3].get('content_sha256_12')}")
            check("no verifier call between the clean primary (req#4) and alternate (req#5)",
                  entries[3].get("model") == args.primary
                  and entries[4].get("model") == args.alternate_model,
                  f"{entries[3].get('model')} -> {entries[4].get('model')}")

    failed = [c for c in checks if not c[1]]
    lines = []
    lines.append(f"mock sequence check: {len(checks) - len(failed)}/{len(checks)} passed "
                 f"(alternate={'yes' if args.alternate else 'no'})")
    for name, ok, detail in checks:
        line = f"{'PASS' if ok else 'FAIL'} {name}"
        if detail and not ok:
            line += f" :: {detail}"
        lines.append(line)
    lines.append("")
    lines.append("Raw sequence:")
    for e in entries:
        lines.append(
            f"  #{e.get('seq')} model={e.get('model')} status={e.get('http_status')} "
            f"role={e.get('role_kind')} scenario={e.get('scenario')} "
            f"has_image={e.get('has_image')} image_mime={e.get('image_mime')} "
            f"image_bytes={e.get('image_bytes')} image_sha12={e.get('image_sha256_12')} "
            f"content_sha12={e.get('content_sha256_12')} "
            f"confidence={e.get('response_confidence')} "
            f"needs_review={e.get('response_needs_review')} "
            f"system_chars={e.get('system_prompt_chars')} max_tokens={e.get('max_tokens')}"
        )
    report = "\n".join(lines)
    print(report)
    if args.report:
        with open(args.report, "w", encoding="utf-8") as handle:
            handle.write(report + "\n")
    if failed:
        print(f"\nFAILED {len(failed)} mock sequence check(s)")
        return 1
    print("\nAll mock sequence checks passed.")
    return 0


if __name__ == "__main__":
    sys.exit(main())

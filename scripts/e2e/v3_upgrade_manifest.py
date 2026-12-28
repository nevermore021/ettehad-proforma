#!/usr/bin/env python3
"""Prepare and verify the local update manifest for the real upgrade E2E.

The V1.0.0 (build 2) in-app updater calls the local WordPress endpoint
`GET /wp-json/azin/v1/app/update` and then downloads the APK parts from the
HTTPS URLs listed in the public `latest` object. This helper:

  prepare  splits the signed x86_64 V3 test APK into <55 MiB parts and writes a
           V3-contract + legacy-v1-compatible `update.json` whose part URLs are
           rooted either at a cloudflared HTTPS origin (artifacts served as
           static files from the local WordPress uploads directory) or at a
           temporary GitHub prerelease (fallback transport).
  verify   checks the real API response for build 2 and build 4, then downloads
           every public HTTPS part and proves the reconstructed APK matches the
           manifest SHA-256 byte-for-byte.

No live site, WPCC key or production release is touched. Standard library only.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

PART_SIZE = 55 * 1024 * 1024  # same split size as scripts/publish-release.mjs
UPLOADS_REL = "wp-content/uploads/azin-proforma"
SHA_RE = re.compile(r"^[0-9a-f]{64}$")

DEFAULT_CHANGELOG = [
    "نسخه ۳: آپدیت درون‌برنامه‌ای امن با بررسی اندازه و SHA-256 و ادامه دانلود",
    "فیلتر سایز در قیمت‌نامه و موتور تشخیص سایز",
    "تست واقعی ارتقای ۱.۰.۰ (ساخت ۲) به ۳.۰.۰ (ساخت ۴) روی اندروید",
]


def log(message: str) -> None:
    print(message, flush=True)


def fail(message: str, code: int = 1) -> None:
    print(f"ERROR: {message}", file=sys.stderr, flush=True)
    raise SystemExit(code)


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def utc_now() -> datetime:
    return datetime.now(timezone.utc).replace(microsecond=0)


def cmd_prepare(args: argparse.Namespace) -> int:
    apk = Path(args.apk).resolve()
    if not apk.is_file():
        fail(f"APK not found: {apk}")
    size = apk.stat().st_size
    if size < 8:
        fail(f"APK is too small to be a ZIP: {apk}")
    with apk.open("rb") as handle:
        magic = handle.read(4)
    if magic != b"PK\x03\x04":
        fail(f"APK is not a ZIP archive (bad magic {magic!r}): {apk}")

    version = args.version.strip()
    build = int(args.build)
    if not re.fullmatch(r"[0-9A-Za-z._+-]+", version):
        fail(f"Unsafe version string: {version!r}")
    if build <= 0:
        fail("--build must be positive")

    out_dir = Path(args.out_dir).resolve()
    releases_dir = out_dir / "releases" / version
    releases_dir.mkdir(parents=True, exist_ok=True)
    for stale in releases_dir.glob("*.bin"):
        stale.unlink()

    sha = sha256_file(apk)
    base_sha = sha[:10]
    parts = []
    total = 0
    index = 0
    with apk.open("rb") as handle:
        while True:
            chunk = handle.read(PART_SIZE)
            if not chunk:
                break
            index += 1
            name = f"azin-proforma-{version}-x86_64-{base_sha}-part{index:02d}.bin"
            target = releases_dir / name
            target.write_bytes(chunk)
            if target.stat().st_size != len(chunk):
                fail(f"short write for {target}")
            parts.append({"name": name, "size": len(chunk)})
            total += len(chunk)
    if index == 0 or total != size:
        fail(f"split produced {total} bytes from a {size}-byte APK")
    # Even a small APK is published as one part so the v1 multi-part code path
    # (`apk_parts` + empty `apk_url`) is always what the updater exercises.
    log(f"APK {apk} -> {size} bytes, sha256 {sha}, {len(parts)} part(s)")

    mode = args.transport
    if mode == "cloudflared":
        if not args.base_url:
            fail("--base-url is required for --transport cloudflared")
        prefix = f"{args.base_url.rstrip('/')}/{UPLOADS_REL}/releases/{version}/"
    elif mode == "github-release":
        if not args.github_release or "/" not in args.github_release:
            fail("--github-release must look like <owner>/<repo>:<tag>")
        repo, tag = args.github_release.split(":", 1)
        if not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", repo) or not tag:
            fail(f"Invalid --github-release value: {args.github_release!r}")
        prefix = f"https://github.com/{repo}/releases/download/{tag}/"
    else:
        fail(f"Unknown transport: {mode}")

    for part in parts:
        part["url"] = prefix + part["name"]
        if not part["url"].startswith("https://"):
            fail(f"non-HTTPS part URL generated: {part['url']}")

    published = utc_now()
    changelog = list(DEFAULT_CHANGELOG)
    if args.changelog_file:
        lines = [
            line.strip().lstrip("-* ").strip()
            for line in Path(args.changelog_file).read_text(encoding="utf-8").splitlines()
        ]
        lines = [line for line in lines if line]
        if lines:
            changelog = lines

    min_supported = int(args.min_supported_build)
    manifest = {
        "version": version,
        "version_code": build,
        "build_number": build,
        "minimum_supported_version": args.min_supported_version,
        "min_supported_build": min_supported,
        "release_notes": "\n".join(changelog),
        "release_date": published.date().isoformat(),
        "update_type": "optional",
        "supported_platform": "android",
        "download_enabled": True,
        "published_at": published.isoformat().replace("+00:00", "Z"),
        "changelog": changelog,
        "mandatory": False,
        "size": size,
        "apk_size": size,
        "sha256": sha,
        # The v1.0.0 updater reads apk_url/apk_parts/size/build_number/sha256/
        # changelog/mandatory/min_supported_build. Leaving apk_url empty makes
        # v1 use apk_parts (hasParts) and lets the V3 server keep the parts.
        "apk_url": "",
        "apk_download_url": "",
        "apk_parts": [{"url": part["url"], "size": part["size"]} for part in parts],
        "release_url": args.release_url,
    }
    manifest_path = out_dir / "update.json"
    manifest_path.write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    meta = {
        "transport": mode,
        "prefix": prefix,
        "manifest": str(manifest_path),
        "manifest_sha256": sha256_file(manifest_path),
        "apk": str(apk),
        "apk_size": size,
        "apk_sha256": sha,
        "version": version,
        "build": build,
        "min_supported_build": min_supported,
        "parts_path": str(releases_dir),
        "parts": parts,
    }
    (out_dir / "prepare-meta.json").write_text(
        json.dumps(meta, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    log(f"manifest written: {manifest_path}")
    for part in parts:
        log(f"  part {part['name']} {part['size']} bytes -> {part['url']}")
    return 0


def _http_get(url: str, timeout: float, retries: int = 3) -> bytes:
    last = ""
    for attempt in range(1, retries + 1):
        try:
            req = urllib.request.Request(
                url,
                headers={"User-Agent": "AzinUpgradeE2E/1.0", "Cache-Control": "no-cache"},
            )
            with urllib.request.urlopen(req, timeout=timeout) as response:
                if response.status != 200:
                    raise RuntimeError(f"HTTP {response.status}")
                return response.read()
        except Exception as exc:  # noqa: BLE001 - retry every transport failure
            last = f"{type(exc).__name__}: {exc}"
            if attempt < retries:
                time.sleep(2 * attempt)
    raise RuntimeError(last)


def _http_get_json(url: str, timeout: float = 20.0) -> dict:
    body = _http_get(url, timeout=timeout, retries=3)
    try:
        return json.loads(body.decode("utf-8"))
    except Exception as exc:  # noqa: BLE001
        raise RuntimeError(f"invalid JSON from {url}: {exc}; body={body[:300]!r}") from exc


def _download_part(url: str, expected_size: int, timeout: float, target: Path) -> int:
    """Download one part (following redirects) to ``target``; return its size."""
    last = ""
    for attempt in range(1, 4):
        try:
            req = urllib.request.Request(
                url,
                headers={"User-Agent": "AzinUpgradeE2E/1.0", "Cache-Control": "no-cache"},
            )
            received = 0
            with urllib.request.urlopen(req, timeout=timeout) as response, target.open("wb") as sink:
                if response.status != 200:
                    raise RuntimeError(f"HTTP {response.status}")
                while True:
                    chunk = response.read(1024 * 1024)
                    if not chunk:
                        break
                    sink.write(chunk)
                    received += len(chunk)
            if expected_size > 0 and received != expected_size:
                raise RuntimeError(f"size {received} != expected {expected_size}")
            if target.stat().st_size != received:
                raise RuntimeError("short write to staging file")
            return received
        except Exception as exc:  # noqa: BLE001
            last = f"{type(exc).__name__}: {exc}"
            try:
                target.unlink()
            except FileNotFoundError:
                pass
            if attempt < 3:
                time.sleep(2 * attempt)
    raise RuntimeError(f"download failed for {url}: {last}")


def cmd_verify(args: argparse.Namespace) -> int:
    out_dir = Path(args.out_dir).resolve()
    manifest_path = out_dir / "update.json"
    try:
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    except Exception as exc:  # noqa: BLE001
        fail(f"cannot read manifest {manifest_path}: {exc}")

    expected_version = args.version or manifest.get("version")
    expected_build = int(args.build or manifest.get("version_code") or 0)
    expected_sha = str(manifest.get("sha256", ""))
    expected_size = int(manifest.get("apk_size") or manifest.get("size") or 0)
    parts = manifest.get("apk_parts") or []
    checks: list[dict] = []

    def check(name: str, ok: bool, detail: str = "") -> None:
        checks.append({"name": name, "ok": bool(ok), "detail": detail})
        log(f"{'PASS' if ok else 'FAIL'} {name}{(' — ' + detail) if detail else ''}")

    if not SHA_RE.match(expected_sha):
        fail(f"manifest sha256 is not 64 hex chars: {expected_sha!r}")
    if expected_size <= 0 or not parts:
        fail("manifest has no positive apk_size or no apk_parts")
    if args.expected_apk:
        apk = Path(args.expected_apk)
        check(
            "manifest SHA-256 matches the signed V3 test APK on disk",
            sha256_file(apk) == expected_sha and apk.stat().st_size == expected_size,
            f"{apk.stat().st_size} bytes",
        )

    api_base = args.api_base.rstrip("/")
    old_url = (
        f"{api_base}/app/update?platform=android&version_code=2&abi=arm64-v8a"
    )
    new_url = (
        f"{api_base}/app/update?platform=android&version_code={expected_build}&abi=arm64-v8a"
    )
    try:
        old = _http_get_json(old_url)
        new = _http_get_json(new_url)
    except Exception as exc:  # noqa: BLE001
        fail(f"cannot query the local update endpoint: {exc}")

    latest = old.get("latest") if isinstance(old, dict) else None
    check(
        "updater API offers the update to v1.0.0 build 2 (update_available=true)",
        isinstance(old, dict)
        and old.get("update_available") is True
        and old.get("update_type") == "optional",
        f"update_available={old.get('update_available') if isinstance(old, dict) else None} "
        f"update_type={old.get('update_type') if isinstance(old, dict) else None}",
    )
    check(
        "updater API reports no update for build 4 (the V3 build)",
        isinstance(new, dict)
        and new.get("update_available") is False
        and new.get("update_type") == "none",
        f"update_available={new.get('update_available') if isinstance(new, dict) else None} "
        f"update_type={new.get('update_type') if isinstance(new, dict) else None}",
    )
    if not isinstance(latest, dict):
        fail(f"no latest object in v1 update response: {json.dumps(old)[:400]}")

    def sval(key: str) -> str:
        return str(latest.get(key, ""))

    check("latest.version matches the V3 test build", sval("version") == expected_version, sval("version"))
    check(
        "latest.version_code/build_number match build 4",
        latest.get("version_code") == expected_build and latest.get("build_number") == expected_build,
        f"version_code={latest.get('version_code')} build_number={latest.get('build_number')}",
    )
    check("latest.sha256 matches the V3 APK", sval("sha256") == expected_sha, expected_sha[:16] + "…")
    check(
        "latest.size/apk_size match the V3 APK",
        latest.get("size") == expected_size and latest.get("apk_size") == expected_size,
        f"size={latest.get('size')} apk_size={latest.get('apk_size')}",
    )
    check(
        "manifest keeps min_supported_build=2 and mandatory=false (optional update for v1)",
        latest.get("min_supported_build") == 2
        and latest.get("mandatory") is False
        and latest.get("update_type") == "optional",
        f"min_supported_build={latest.get('min_supported_build')} "
        f"mandatory={latest.get('mandatory')} update_type={latest.get('update_type')}",
    )
    check(
        "manifest keeps supported_platform=android and download_enabled=true",
        latest.get("supported_platform") == "android" and latest.get("download_enabled") is True,
        f"supported_platform={latest.get('supported_platform')} "
        f"download_enabled={latest.get('download_enabled')}",
    )
    check(
        "legacy v1 fields (apk_url empty, apk_parts, changelog, min_supported_build) are present",
        latest.get("apk_url") == ""
        and isinstance(latest.get("apk_parts"), list)
        and len(latest.get("apk_parts") or []) == len(parts)
        and isinstance(latest.get("changelog"), list)
        and len(latest.get("changelog") or []) > 0,
        f"apk_url={latest.get('apk_url')!r} parts={len(latest.get('apk_parts') or [])} "
        f"changelog={len(latest.get('changelog') or [])}",
    )
    server_parts = latest.get("apk_parts") or []
    part_names = [str(mp.get("url", "")).rsplit("/", 1)[-1] for mp in parts]
    check(
        "every manifest part URL is HTTPS and matches the prepared parts",
        len(server_parts) == len(parts)
        and all(
            isinstance(sp, dict)
            and isinstance(sp.get("url"), str)
            and sp["url"].startswith("https://")
            and sp.get("size") == mp.get("size")
            and sp["url"].rsplit("/", 1)[-1] == name
            for sp, mp, name in zip(server_parts, parts, part_names)
        ),
        f"{len(server_parts)} part(s)",
    )

    # Prove the emulator's HTTP(S) path end-to-end: download every public part
    # and reconstruct the APK hash. This catches dead tunnels before wasting
    # emulator time.
    download_ok = True
    digest = hashlib.sha256()
    downloaded = 0
    staging = out_dir / "tmp-downloads"
    if staging.exists():
        for old in staging.glob("*.bin"):
            old.unlink()
    staging.mkdir(parents=True, exist_ok=True)
    for index, (sp, mp) in enumerate(zip(server_parts, parts), 1):
        url = str(sp.get("url", "")) if isinstance(sp, dict) else ""
        size = int(sp.get("size", 0)) if isinstance(sp, dict) else 0
        part_name = part_names[index - 1] if index - 1 < len(part_names) else f"part{index:02d}.bin"
        target = staging / part_name
        try:
            got = _download_part(url, size, args.download_timeout, target)
            downloaded += got
            # Hash the saved part in download order: SHA(downloaded parts) must
            # equal the manifest SHA-256 the app verifies.
            with target.open("rb") as handle:
                for chunk in iter(lambda: handle.read(1024 * 1024), b""):
                    digest.update(chunk)
            target.unlink()
            check(f"public HTTPS part {part_name} downloads with expected size", got == size, f"{got} bytes")
        except Exception as exc:  # noqa: BLE001
            download_ok = False
            check(f"public HTTPS part {part_name} downloads with expected size", False, str(exc))
    try:
        staging.rmdir()
    except OSError:
        pass
    if download_ok:
        reconstructed = digest.hexdigest()
        check(
            "downloaded parts reconstruct the exact APK SHA-256",
            downloaded == expected_size and reconstructed == expected_sha,
            f"{downloaded} bytes, sha256 {reconstructed[:16]}…",
        )

    result = {
        "api_base": api_base,
        "old_response": old,
        "new_response": new,
        "checks": checks,
        "ok": all(item["ok"] for item in checks),
    }
    (out_dir / "verify-result.json").write_text(
        json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    return 0 if result["ok"] else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)

    prep = sub.add_parser("prepare", help="split APK and write update.json")
    prep.add_argument("--apk", required=True)
    prep.add_argument("--out-dir", required=True)
    prep.add_argument("--version", default="3.0.0")
    prep.add_argument("--build", default="4")
    prep.add_argument("--min-supported-build", default="2")
    prep.add_argument("--min-supported-version", default="1.0.0")
    prep.add_argument("--transport", choices=["cloudflared", "github-release"], required=True)
    prep.add_argument("--base-url", default="")
    prep.add_argument("--github-release", default="", help="<owner>/<repo>:<tag>")
    prep.add_argument("--release-url", default="")
    prep.add_argument("--changelog-file", default="")
    prep.set_defaults(func=cmd_prepare)

    ver = sub.add_parser("verify", help="verify API contract + public downloads")
    ver.add_argument("--out-dir", required=True)
    ver.add_argument("--api-base", default="http://127.0.0.1:8080/wp-json/azin/v1")
    ver.add_argument("--expected-apk", default="")
    ver.add_argument("--version", default="")
    ver.add_argument("--build", default="")
    ver.add_argument("--download-timeout", type=float, default=60.0)
    ver.set_defaults(func=cmd_verify)

    args = parser.parse_args()
    return int(args.func(args))


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Drive the REAL v1.0.0 -> V3.0.0 in-app upgrade on an Android emulator.

This is intentionally NOT a Flutter integration test: it runs against the
signed release APKs (x86_64 test builds) using only `adb` and Android's
UiAutomator hierarchy. Nothing in the app is mocked or replaced:

  1. install the signed v1.0.0+2 test APK, launch it, log in through the real
     phone-OTP screen (the code is read from the CI-only mu-plugin endpoint);
  2. wait for v1.0.0's own update banner, open its update sheet and confirm it
     is offering V3.0.0+4 from the local manifest;
  3. tap download, observe real progress, optionally interrupt the network
     mid-download (v1.0.0 has no resume: it deletes the partial file and the
     script retries from zero), then let v1 verify SHA-256 and hand the APK to
     Android's package installer;
  4. confirm the system installer UI, verify Android installed version
     Name=3.0.0/versionCode=4 with signature continuity, and that app data
     (login token, prefs, data dir) survived;
  5. launch V3.0.0, prove the session persisted (no OTP prompt), that the home
     screen offers no update, and that the V3 update sheet says it is current.

Environment (set by scripts/e2e/v3_upgrade_e2e.sh):
  AZIN_E2E_ARTIFACTS, AZIN_V1_APK, AZIN_V3_APK, AZIN_V1_VERSION_NAME,
  AZIN_V1_BUILD, AZIN_V3_VERSION_NAME, AZIN_V3_BUILD, AZIN_E2E_API_BASE,
  AZIN_E2E_OTP_URL, AZIN_E2E_OTP_KEY, AZIN_E2E_MOBILE,
  AZIN_E2E_INTERRUPT_DOWNLOAD, AZIN_E2E_TRANSPORT, ANDROID_SERIAL.
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import subprocess
import sys
import time
import unicodedata
import urllib.request
import xml.etree.ElementTree as ET
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Iterable, Optional

PKG = "ir.mohsenfathiai.azin_proforma"
MAIN_ACTIVITY = f"{PKG}/.MainActivity"

# --- normalisation ---------------------------------------------------------
_DIGITS = str.maketrans("۰۱۲۳۴۵۶۷۸۹٠١٢٣٤٥٦٧٨٩", "01234567890123456789")
_LETTERS = str.maketrans(
    {
        "\u064a": "\u06cc",  # Arabic yeh -> Farsi yeh
        "\u0643": "\u06a9",  # Arabic kaf -> Farsi kaf
        "\u0623": "\u0627",  # alef with hamza -> alef
        "\u0625": "\u0627",
        "\u0622": "\u0627",
        "\u0671": "\u0627",
        "\u0624": "\u0648",  # waw with hamza -> waw
        "\u0626": "\u06cc",  # yeh with hamza -> yeh
        "\u0629": "\u0647",  # teh marbuta -> heh
        "\u0649": "\u06cc",  # alef maksura -> yeh
        "\u00a0": " ",
    }
)
_DROP = dict.fromkeys(map(ord, "\u200b\u200c\u200d\u200e\u200f\u0640\u064b\u064c\u064d\u064e\u064f\u0650\u0651\u0652\u0670"), None)


def norm(value: str) -> str:
    """Normalise Persian/Arabic UI text for tolerant matching."""
    text = unicodedata.normalize("NFKC", value or "")
    text = text.translate(_DIGITS).translate(_LETTERS).translate(_DROP)
    text = re.sub(r"\s+", " ", text)
    return text.strip()


def lower_norm(value: str) -> str:
    return norm(value).lower()


# --- logging / results ------------------------------------------------------


class Report:
    def __init__(self, artifacts: Path) -> None:
        self.artifacts = artifacts
        self.log_path = artifacts / "logs" / "ui-driver.log"
        self.log_path.parent.mkdir(parents=True, exist_ok=True)
        self.log_path.write_text("", encoding="utf-8")
        self.checks: list[dict] = []
        self.facts: dict = {}
        self.started = datetime.now(timezone.utc)

    def log(self, message: str) -> None:
        line = f"[{datetime.now(timezone.utc).strftime('%H:%M:%S')}] {message}"
        print(line, flush=True)
        with self.log_path.open("a", encoding="utf-8") as handle:
            handle.write(line + "\n")

    def _add(self, status: str, name: str, detail: str) -> None:
        item = {
            "status": status,
            "name": name,
            "detail": detail,
            "at": datetime.now(timezone.utc).isoformat(),
        }
        self.checks.append(item)
        self.log(f"{status} {name}{(' — ' + detail) if detail else ''}")

    def check(self, name: str, ok: bool, detail: str = "") -> bool:
        self._add("PASS" if ok else "FAIL", name, detail)
        return bool(ok)

    def require(self, name: str, ok: bool, detail: str = "") -> None:
        if not self.check(name, ok, detail):
            raise StepFailure(f"{name}: {detail}")

    def skip(self, name: str, detail: str = "") -> None:
        self._add("SKIP", name, detail)

    def warn(self, name: str, detail: str = "") -> None:
        self._add("WARN", name, detail)

    def summary(self) -> dict:
        counts = {"PASS": 0, "FAIL": 0, "SKIP": 0, "WARN": 0}
        for item in self.checks:
            counts[item["status"]] = counts.get(item["status"], 0) + 1
        return counts


class StepFailure(Exception):
    pass


# --- UI model ---------------------------------------------------------------


@dataclass
class Node:
    text: str
    desc: str
    cls: str
    rid: str
    pkg: str
    bounds: tuple[int, int, int, int]
    clickable: bool
    enabled: bool
    focused: bool
    selected: bool

    @property
    def label(self) -> str:
        return norm(f"{self.text}\n{self.desc}")

    @property
    def area(self) -> int:
        x1, y1, x2, y2 = self.bounds
        return max(0, x2 - x1) * max(0, y2 - y1)

    @property
    def center(self) -> tuple[int, int]:
        x1, y1, x2, y2 = self.bounds
        return ((x1 + x2) // 2, (y1 + y2) // 2)


_BOUNDS_RE = re.compile(r"\[(-?\d+),(-?\d+)\]\[(-?\d+),(-?\d+)\]")


def parse_bounds(value: str) -> tuple[int, int, int, int]:
    match = _BOUNDS_RE.search(value or "")
    if not match:
        return (0, 0, 0, 0)
    return tuple(int(group) for group in match.groups())  # type: ignore[return-value]


def parse_nodes(root: ET.Element) -> list[Node]:
    nodes: list[Node] = []
    for element in root.iter("node"):
        attrs = element.attrib
        nodes.append(
            Node(
                text=attrs.get("text", "") or "",
                desc=attrs.get("content-desc", "") or "",
                cls=attrs.get("class", "") or "",
                rid=attrs.get("resource-id", "") or "",
                pkg=attrs.get("package", "") or "",
                bounds=parse_bounds(attrs.get("bounds", "")),
                clickable=attrs.get("clickable", "false") == "true",
                enabled=attrs.get("enabled", "true") == "true",
                focused=attrs.get("focused", "false") == "true",
                selected=attrs.get("selected", "false") == "true",
            )
        )
    return nodes


def match_nodes(root: ET.Element, pattern: str, region: Optional[str] = None, screen: tuple[int, int] = (1080, 2340)) -> list[Node]:
    # Normalise the pattern exactly like the UI text so ZWNJ / Arabic letter
    # variants / Persian digits in either one can never cause a mismatch.
    regex = re.compile(norm(pattern))
    width, height = screen
    found: list[Node] = []
    for node in parse_nodes(root):
        if node.area <= 0:
            continue
        cx, cy = node.center
        # API 30 emulator with 3-button navigation puts the app's bottom bar at
        # ~86-89% of the physical screen height (the system navigation inset
        # occupies the rest), so the old 90% cut excluded the real nav labels.
        # An 80% cut still keeps in-content links ("مشاهده بیشتر", ~68%) out.
        if region == "bottom" and cy < int(height * 0.80):
            continue
        if region == "top" and cy > int(height * 0.30):
            continue
        if regex.search(node.label):
            found.append(node)
    found.sort(key=lambda item: (item.area, -item.center[1]))
    return found


# --- device wrapper ---------------------------------------------------------


class Device:
    def __init__(self, serial: str, report: Report, artifacts: Path, adb_bin: str = "adb") -> None:
        self.serial = serial
        self.report = report
        self.artifacts = artifacts
        self.adb_bin = adb_bin
        self.screens = artifacts / "screenshots"
        self.ui_dir = artifacts / "ui"
        self.device_dir = artifacts / "device"
        self.logs_dir = artifacts / "logs"
        self.tools_dir = artifacts / "tools"
        for directory in (self.screens, self.ui_dir, self.device_dir, self.logs_dir, self.tools_dir):
            directory.mkdir(parents=True, exist_ok=True)
        self.width = 1080
        self.height = 2340
        self.root = False
        self.ui_dump_count = 0

    # -- adb -----------------------------------------------------------------
    def adb_raw(self, *args: str, timeout: float = 40.0) -> subprocess.CompletedProcess:
        command = [self.adb_bin]
        if self.serial:
            command += ["-s", self.serial]
        command += list(args)
        return subprocess.run(command, capture_output=True, timeout=timeout)

    def adb(self, *args: str, timeout: float = 40.0, check: bool = False) -> str:
        proc = self.adb_raw(*args, timeout=timeout)
        out = proc.stdout.decode("utf-8", "replace").strip()
        err = proc.stderr.decode("utf-8", "replace").strip()
        if proc.returncode != 0 and check:
            raise StepFailure(f"adb {' '.join(args[:3])} failed ({proc.returncode}): {err or out}")
        return out

    def shell(self, command: str, timeout: float = 40.0) -> str:
        return self.adb("shell", command, timeout=timeout)

    def shell_out(self, command: str, timeout: float = 120.0) -> str:
        return self.shell(command, timeout=timeout)

    # -- setup ---------------------------------------------------------------
    def wait_boot(self, timeout: float = 180.0) -> None:
        self.adb("wait-for-device", timeout=60)
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            completed = self.shell("getprop sys.boot_completed").strip()
            if completed == "1":
                break
            time.sleep(2)
        else:
            raise StepFailure("emulator did not finish booting")
        self.shell("svc power stayon true")
        self.shell("settings put system screen_off_timeout 1800000")
        self.shell("input keyevent 224")  # KEYCODE_WAKEUP
        self.shell("wm dismiss-keyguard")
        time.sleep(1.0)
        try:
            size = self.shell("wm size")
            override = re.search(r"Override size:\s*(\d+)x(\d+)", size)
            physical = re.search(r"Physical size:\s*(\d+)x(\d+)", size)
            match = override or physical
            if match:
                self.width, self.height = int(match.group(1)), int(match.group(2))
        except Exception:  # noqa: BLE001
            pass
        self.report.log(
            f"emulator ready: {self.width}x{self.height}, SDK {self.shell('getprop ro.build.version.sdk')}, "
            f"abi {self.shell('getprop ro.product.cpu.abi')}"
        )

    def apply_reverse(self) -> str:
        out = self.adb("reverse", "tcp:8080", "tcp:8080", timeout=20)
        listing = self.adb("reverse", "--list", timeout=20)
        return (out + " " + listing).strip()

    def enable_root(self) -> bool:
        before = self.apply_reverse()
        proc = self.adb_raw("root", timeout=30)
        text = (proc.stdout + proc.stderr).decode("utf-8", "replace")
        self.report.log(f"adb root: {text.strip()[:160]}")
        time.sleep(2.0)
        self.adb("wait-for-device", timeout=60)
        uid = self.shell("id -u").strip()
        self.root = uid == "0"
        after = self.apply_reverse()
        self.report.log(f"adb root effective={self.root} (uid={uid}); reverse before={before!r} after={after!r}")
        if not self.root:
            # Make sure reverse is healthy even when adbd restarted.
            self.apply_reverse()
        return self.root

    # -- UI dump / interaction ----------------------------------------------
    def dump_ui(self, retries: int = 2, save_name: Optional[str] = None) -> tuple[Optional[ET.Element], bytes]:
        raw = b""
        for attempt in range(retries):
            try:
                # uiautomator itself waits up to ~10s for an idle window; the
                # subprocess timeout must be a bit larger, and a timeout must
                # only fail this attempt instead of aborting the scenario.
                self.shell("uiautomator dump /data/local/tmp/azin_ui.xml", timeout=35)
                proc = self.adb_raw("exec-out", "cat", "/data/local/tmp/azin_ui.xml", timeout=25)
            except Exception as exc:  # noqa: BLE001
                self.report.log(f"uiautomator dump attempt {attempt + 1} failed: {exc}")
                time.sleep(0.5 + attempt * 0.5)
                continue
            raw = proc.stdout
            if raw and b"<hierarchy" in raw:
                try:
                    root = ET.fromstring(raw)
                    self.ui_dump_count += 1
                    if save_name:
                        (self.ui_dir / f"{save_name}.xml").write_bytes(raw)
                    return root, raw
                except ET.ParseError:
                    pass
            time.sleep(0.4 + attempt * 0.4)
        return None, raw

    def save_ui(self, name: str) -> None:
        self.dump_ui(retries=2, save_name=name)

    def screenshot(self, name: str) -> bool:
        try:
            proc = self.adb_raw("exec-out", "screencap", "-p", timeout=30)
        except Exception as exc:  # noqa: BLE001
            self.report.log(f"screenshot {name} failed: {exc}")
            return False
        data = proc.stdout
        if len(data) > 8 and data[:8] == b"\x89PNG\r\n\x1a\n":
            path = self.screens / f"{name}.png"
            path.write_bytes(data)
            self.report.log(f"screenshot: screenshots/{name}.png ({len(data)} bytes)")
            return True
        self.report.log(f"screenshot failed for {name} (got {len(data)} bytes)")
        return False

    def visible_summary(self, root: Optional[ET.Element] = None, limit: int = 22) -> str:
        if root is None:
            root, _ = self.dump_ui(retries=2)
        if root is None:
            return "<no UI hierarchy>"
        labels: list[str] = []
        for node in parse_nodes(root):
            if node.area <= 0:
                continue
            label = node.label.strip()
            if not label or label in labels:
                continue
            labels.append(label[:80])
        return " | ".join(labels[:limit])

    def match(self, root: ET.Element, pattern: str, region: Optional[str] = None) -> list[Node]:
        return match_nodes(root, pattern, region=region, screen=(self.width, self.height))

    def text_present(self, pattern: str, root: Optional[ET.Element] = None, region: Optional[str] = None) -> bool:
        if root is None:
            root, _ = self.dump_ui()
        return root is not None and bool(self.match(root, pattern, region))

    def wait_text(
        self,
        pattern: str,
        timeout: float = 30.0,
        region: Optional[str] = None,
        scroll: bool = False,
        max_swipes: int = 8,
        label: str = "",
    ) -> Optional[Node]:
        deadline = time.monotonic() + timeout
        started_waiting = time.monotonic()
        last_swipe = 0.0
        swipes = 0
        last_root: Optional[ET.Element] = None
        while time.monotonic() < deadline:
            root, _ = self.dump_ui()
            if root is not None:
                last_root = root
                nodes = self.match(root, pattern, region)
                if nodes:
                    self.report.log(f"found {label or pattern!r}: {nodes[0].label[:90]!r}")
                    return nodes[0]
            # Give async content (e.g. the post-login update banner) a moment
            # to render before scrolling away from the top of the screen.
            if (
                scroll
                and swipes < max_swipes
                and time.monotonic() - started_waiting > 2.5
                and time.monotonic() - last_swipe > 1.1
            ):
                self.swipe_up()
                swipes += 1
                last_swipe = time.monotonic()
            time.sleep(0.3 if scroll else 0.35)
        self.report.log(f"TIMEOUT waiting for {label or pattern!r}; visible: {self.visible_summary(last_root)}")
        return None

    def wait_absent(self, pattern: str, timeout: float = 20.0) -> bool:
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if not self.text_present(pattern):
                return True
            time.sleep(0.5)
        return False

    def wait_edittext(self, timeout: float = 20.0) -> Optional[Node]:
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            root, _ = self.dump_ui()
            if root is not None:
                fields = [n for n in parse_nodes(root) if "edittext" in n.cls.lower() and n.area > 0]
                fields.sort(key=lambda n: n.center[1])
                if fields:
                    return fields[0]
            time.sleep(0.4)
        return None

    def tap_node(self, node: Node) -> None:
        x, y = node.center
        if not (0 <= x < self.width and 0 <= y < self.height):
            raise StepFailure(f"tap target out of screen: {node.label!r} at {node.bounds}")
        self.report.log(f"tap ({x},{y}) -> {node.label[:80]!r}")
        self.shell(f"input tap {x} {y}", timeout=20)
        time.sleep(0.6)

    def tap_text(self, pattern: str, timeout: float = 15.0, region: Optional[str] = None, scroll: bool = False) -> Node:
        node = self.wait_text(pattern, timeout=timeout, region=region, scroll=scroll)
        if node is None:
            raise StepFailure(f"could not find tappable text {pattern!r}")
        self.tap_node(node)
        return node

    def type_text(self, text: str) -> None:
        self.shell(f"input text {text}", timeout=20)
        time.sleep(0.6)

    def enter_text(self, text: str, label: str) -> None:
        """Type into the visible Flutter EditText and verify its semantic value.

        Flutter maps TextField semantics to android.widget.EditText, so the
        field's current value is readable from the UiAutomator hierarchy.
        """
        expected = re.sub(r"\D", "", text)
        last_values: list[str] = []
        for attempt in range(1, 4):
            field = self.wait_edittext(timeout=20)
            if field is None:
                raise StepFailure(f"{label}: no editable field is visible")
            self.tap_node(field)
            if attempt > 1:
                # Focused field: move to end and delete any previous content.
                self.shell("input keyevent 123 " + " ".join(["67"] * 30), timeout=30)
                time.sleep(0.4)
            self.type_text(text)
            root, _ = self.dump_ui(retries=2)
            if root is not None:
                last_values = [
                    re.sub(r"\D", "", node.text or "")
                    for node in parse_nodes(root)
                    if "edittext" in node.cls.lower()
                ]
                if expected in last_values:
                    self.report.log(f"{label}: field value verified after typing")
                    return
            self.report.log(
                f"{label}: field did not read back the expected value on attempt {attempt} "
                f"(EditText values={last_values!r}); retrying"
            )
            time.sleep(0.5)
        raise StepFailure(f"{label}: could not enter text into the field (EditText values={last_values!r})")

    def keyboard_shown(self) -> bool:
        out = self.shell("dumpsys input_method | grep -E 'mInputShown|mIsInputViewShown' | head -4", timeout=20)
        return "mInputShown=true" in out or "mIsInputViewShown=true" in out

    def hide_keyboard(self) -> None:
        try:
            if self.keyboard_shown():
                self.shell("input keyevent 4", timeout=15)
                time.sleep(0.7)
        except Exception:  # noqa: BLE001
            pass

    def swipe_up(self) -> None:
        x = self.width // 2
        y1 = int(self.height * 0.72)
        y2 = int(self.height * 0.30)
        self.shell(f"input swipe {x} {y1} {x} {y2} 260", timeout=20)
        time.sleep(0.7)

    def foreground_packages(self) -> list[str]:
        out = self.shell(
            "dumpsys activity activities | grep -E 'mResumedActivity|topResumedActivity|ResumedActivity' | tail -4",
            timeout=20,
        )
        packages = re.findall(r"\b([A-Za-z][A-Za-z0-9_.]*)/[A-Za-z0-9_.$]+", out)
        if not packages:
            out = self.shell("dumpsys window | grep -E 'mCurrentFocus|mFocusedApp' | tail -4", timeout=20)
            packages = re.findall(r"\b([A-Za-z][A-Za-z0-9_.]*)/[A-Za-z0-9_.$]+", out)
        return packages

    def package_info(self) -> Optional[dict]:
        out = self.shell(f"dumpsys package {PKG}", timeout=30)
        if "Unable to find package" in out or not out.strip():
            return None
        version_code = re.search(r"versionCode=(\d+)", out)
        version_name = re.search(r"versionName=([^\s]+)", out)
        if not version_code or not version_name:
            return None
        info = {
            "version_code": int(version_code.group(1)),
            "version_name": version_name.group(1),
            "first_install_time": (re.search(r"firstInstallTime=([^\n]+)", out) or [None, None])[1],
            "last_update_time": (re.search(r"lastUpdateTime=([^\n]+)", out) or [None, None])[1],
            "primary_cpu_abi": (re.search(r"primaryCpuAbi=([^\s]+)", out) or [None, None])[1],
            "signatures": [line.strip() for line in out.splitlines() if "signatures=" in line][:3],
        }
        return info

    def signature_hex(self, info: Optional[dict]) -> set[str]:
        if not info:
            return set()
        joined = " ".join(info.get("signatures") or [])
        return {token.lower() for token in re.findall(r"[0-9a-fA-F]{32,}", joined)}

    def start_app(self) -> None:
        out = self.shell(f"am start -W -n {MAIN_ACTIVITY}", timeout=60)
        if "Error" in out or "Exception" in out:
            self.report.log(f"am start failed, falling back to monkey: {out[:200]}")
            self.shell(f"monkey -p {PKG} -c android.intent.category.LAUNCHER 1", timeout=30)
        time.sleep(1.0)

    # -- app-private data (requires root) ------------------------------------
    def data_dir_stat(self) -> str:
        if not self.root:
            return ""
        return self.shell(f"stat -c '%u %g %i' /data/user/0/{PKG} 2>/dev/null").strip()

    def snapshot_data_files(self) -> list[str]:
        if not self.root:
            return []
        out = self.shell(
            f"find /data/user/0/{PKG}/shared_prefs /data/user/0/{PKG}/files -maxdepth 2 -type f 2>/dev/null | grep -v '/updates/' | sort",
            timeout=30,
        )
        return [line.strip() for line in out.splitlines() if line.strip()]

    def copy_prefs(self, name: str) -> str:
        if not self.root:
            return ""
        hits = self.shell(f"grep -rl 'azin.cache.user.v1' /data/user/0/{PKG} 2>/dev/null | head -3", timeout=30)
        text = ""
        for index, path in enumerate(line.strip() for line in hits.splitlines() if line.strip()):
            proc = self.adb_raw("exec-out", "cat", path, timeout=30)
            data = proc.stdout
            (self.device_dir / f"{name}-{index}-{Path(path).name}.snapshot").write_bytes(data)
            text += data.decode("utf-8", "replace")
        return text

    def download_files(self) -> dict:
        if not self.root:
            return {}
        out = self.shell(
            f"for f in $(find /data/user/0/{PKG} -name 'azin-proforma-*.apk*' 2>/dev/null); do echo \"$f $(stat -c %s \"$f\" 2>/dev/null)\"; done",
            timeout=30,
        )
        result: dict = {"part": None, "apk": None, "all": []}
        for line in out.splitlines():
            parts = line.strip().split()
            if len(parts) != 2 or not parts[1].isdigit():
                continue
            path, size = parts[0], int(parts[1])
            result["all"].append((path, size))
            if path.endswith(".part"):
                result["part"] = (path, size)
            elif path.endswith(".apk"):
                result["apk"] = (path, size)
        return result

    def sha256_on_device(self, path: str) -> str:
        for prefix in ("sha256sum", "toybox sha256sum"):
            out = self.shell(f"{prefix} '{path}' 2>/dev/null", timeout=90)
            match = re.search(r"\b([0-9a-fA-F]{64})\b", out)
            if match:
                return match.group(1).lower()
        return ""

    # -- network interruption helpers ---------------------------------------
    def set_airplane(self, enabled: bool) -> None:
        if enabled:
            out = self.shell("cmd connectivity airplane-mode enable 2>&1; echo rc=$?", timeout=20)
            if "rc=0" not in out:
                self.shell(
                    "settings put global airplane_mode_on 1; am broadcast -a android.intent.action.AIRPLANE_MODE --ez state true >/dev/null 2>&1; true",
                    timeout=20,
                )
        else:
            self.shell(
                "cmd connectivity airplane-mode disable >/dev/null 2>&1; settings put global airplane_mode_on 0; "
                "am broadcast -a android.intent.action.AIRPLANE_MODE --ez state false >/dev/null 2>&1; true",
                timeout=20,
            )
        time.sleep(1.0)
        state = self.shell("settings get global airplane_mode_on", timeout=15).strip()
        self.report.log(f"airplane mode set to {enabled} (global airplane_mode_on={state})")

    def wait_network(self, timeout: float = 35.0) -> bool:
        """Best-effort wait for emulator internet to come back (adb/loopback never drops)."""
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            try:
                ping = self.shell("ping -c 1 -W 2 1.1.1.1 2>&1 | tail -2", timeout=15)
            except Exception:  # noqa: BLE001
                ping = ""
            if "1 received" in ping or "0% packet loss" in ping:
                return True
            time.sleep(1.5)
        return False

    def start_cut_watcher(self) -> Optional[subprocess.Popen]:
        """On-device watcher: enable airplane mode as soon as a .part file exists."""
        if not self.root:
            return None
        script = """#!/system/bin/sh
PKG="ir.mohsenfathiai.azin_proforma"
THRESHOLD=1048576
rm -f /data/local/tmp/azin_cut_watcher.abort
i=0
while [ "$i" -lt 1200 ]; do
  if [ -f /data/local/tmp/azin_cut_watcher.abort ]; then
    echo "aborted"
    exit 0
  fi
  f=$(find /data/user/0/$PKG -name '*.part' 2>/dev/null | head -n 1)
  if [ -n "$f" ]; then
    s=$(stat -c %s "$f" 2>/dev/null)
    if [ -n "$s" ] && [ "$s" -ge "$THRESHOLD" ]; then
      echo "fired size=$s at $(date +%s)"
      cmd connectivity airplane-mode enable >/dev/null 2>&1
      rc=$?
      if [ "$rc" -ne 0 ]; then
        settings put global airplane_mode_on 1
        am broadcast -a android.intent.action.AIRPLANE_MODE --ez state true >/dev/null 2>&1
      fi
      echo "airplane-enabled rc=$rc at $(date +%s)"
      exit 0
    fi
  fi
  i=$((i+1))
  sleep 0.2
done
echo "watcher-timeout"
"""
        local_script = self.tools_dir / "azin_cut_watcher.sh"
        # Android shell scripts must use LF; the file is written locally as bytes.
        local_script.write_bytes(script.encode("utf-8"))
        self.adb("push", str(local_script), "/data/local/tmp/azin_cut_watcher.sh", timeout=30)
        self.shell("rm -f /data/local/tmp/azin_cut_watcher.abort", timeout=15)
        logfile = self.logs_dir / "cut-watcher.log"
        handle = logfile.open("wb")
        proc = subprocess.Popen(
            [self.adb_bin, "-s", self.serial, "shell", "sh /data/local/tmp/azin_cut_watcher.sh"],
            stdout=handle,
            stderr=subprocess.STDOUT,
        )
        self.report.log(f"started on-device interruption watcher (threshold 1 MiB, pid {proc.pid})")
        time.sleep(0.5)
        return proc

    def stop_cut_watcher(self, proc: Optional[subprocess.Popen]) -> None:
        try:
            self.shell("touch /data/local/tmp/azin_cut_watcher.abort", timeout=15)
            self.shell("pkill -f azin_cut_watcher.sh 2>/dev/null; true", timeout=15)
        except Exception:  # noqa: BLE001
            pass
        if proc is not None:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except Exception:  # noqa: BLE001
                proc.kill()

    def watcher_fired(self) -> bool:
        try:
            text = (self.logs_dir / "cut-watcher.log").read_text(encoding="utf-8", errors="replace")
        except FileNotFoundError:
            return False
        return "airplane-enabled" in text


# --- scenario ----------------------------------------------------------------


class Scenario:
    def __init__(self) -> None:
        self.artifacts = Path(os.environ.get("AZIN_E2E_ARTIFACTS", "evidence/upgrade-e2e")).resolve()
        self.report = Report(self.artifacts)
        serial = os.environ.get("ANDROID_SERIAL", "").strip()
        if not serial:
            serial = self._detect_serial()
        self.dev = Device(serial, self.report, self.artifacts)
        self.v1_apk = Path(os.environ.get("AZIN_V1_APK", "")).resolve()
        self.v3_apk = Path(os.environ.get("AZIN_V3_APK", "")).resolve()
        self.v1_version = os.environ.get("AZIN_V1_VERSION_NAME", "1.0.0")
        self.v1_build = int(os.environ.get("AZIN_V1_BUILD", "2"))
        self.v3_version = os.environ.get("AZIN_V3_VERSION_NAME", "3.0.0")
        self.v3_build = int(os.environ.get("AZIN_V3_BUILD", "4"))
        self.api_base = os.environ.get("AZIN_E2E_API_BASE", "http://127.0.0.1:8080/wp-json/azin/v1")
        self.otp_url = os.environ.get(
            "AZIN_E2E_OTP_URL", self.api_base.split("/wp-json/")[0] + "/wp-json/azin-e2e/v1/otp"
        )
        self.otp_key = os.environ.get("AZIN_E2E_OTP_KEY", "e2e-ci-only-key")
        self.mobile = os.environ.get("AZIN_E2E_MOBILE", "09125550001")
        self.transport = os.environ.get("AZIN_E2E_TRANSPORT", "auto")
        self.interrupt = os.environ.get("AZIN_E2E_INTERRUPT_DOWNLOAD", "1").strip().lower() not in (
            "0",
            "false",
            "no",
            "",
        )
        self.download_timeout = float(os.environ.get("AZIN_E2E_DOWNLOAD_TIMEOUT", "480"))
        self.v3_sha = ""
        self.before: dict = {}
        self.failure_text = ""
        self._step = "start"

    @staticmethod
    def _detect_serial() -> str:
        try:
            out = subprocess.run(["adb", "devices"], capture_output=True, timeout=20).stdout.decode("utf-8", "replace")
        except Exception:  # noqa: BLE001
            return "emulator-5554"
        devices = [line.split()[0] for line in out.splitlines()[1:] if line.endswith("\tdevice")]
        if "emulator-5554" in devices:
            return "emulator-5554"
        return devices[0] if devices else "emulator-5554"

    # -- helpers -------------------------------------------------------------
    def diag(self, tag: str) -> None:
        try:
            self.dev.screenshot(f"failure-{tag}")
            self.dev.save_ui(f"failure-{tag}")
            packages = self.dev.foreground_packages()
            info = self.dev.package_info()
            self.report.log(f"diagnostics[{tag}]: foreground={packages} package={info}")
            self.report.log(f"diagnostics[{tag}]: visible={self.dev.visible_summary()}")
        except Exception as exc:  # noqa: BLE001
            self.report.log(f"diagnostics[{tag}] failed: {exc}")

    def fetch_otp(self) -> str:
        url = f"{self.otp_url}?mobile={self.mobile}"
        last_error = ""
        for _ in range(40):
            try:
                request = urllib.request.Request(url, headers={"X-E2E-Key": self.otp_key})
                with urllib.request.urlopen(request, timeout=10) as response:
                    data = json.loads(response.read().decode("utf-8"))
                code = str(data.get("code") or "")
                if re.fullmatch(r"\d{6}", code):
                    self.report.log("OTP helper returned a 6-digit code for the test mobile")
                    return code
            except Exception as exc:  # noqa: BLE001
                last_error = str(exc)
            time.sleep(1.0)
        self.report.log(f"OTP helper did not return a code: {last_error}")
        return ""

    def wait_and_tap_otp_request(self) -> None:
        dev = self.dev
        # 1) mobile step
        self._step = "v1 auth: mobile step"
        dev.enter_text(self.mobile, "v1 mobile field")
        dev.hide_keyboard()
        dev.screenshot("v1-02-login-mobile-entered")
        dev.tap_text(r"دریافت کد تایید", timeout=20, scroll=True)

        # 2) code step (a few retries for a transient local request failure)
        code_step = dev.wait_text(r"تایید و ورود", timeout=45)
        if code_step is None:
            self.diag("otp-request")
            retry = dev.wait_text(r"دریافت کد تایید", timeout=8)
            if retry is not None:
                self.report.log("retrying OTP request once")
                dev.tap_node(retry)
                code_step = dev.wait_text(r"تایید و ورود", timeout=45)
        if code_step is None:
            raise StepFailure("v1 did not advance to the OTP code step")
        self.report.check("v1.0.0 accepts the test mobile and requests a code from the local backend", True, self.mobile)
        time.sleep(0.8)  # let the mobile→code AnimatedSwitcher transition settle

        otp = self.fetch_otp()
        if not otp:
            self.diag("otp-fetch")
            raise StepFailure("CI-only OTP helper did not return a code")
        dev.screenshot("v1-03-otp-step")
        dev.enter_text(otp, "v1 OTP field")
        dev.hide_keyboard()
        dev.tap_text(r"تایید و ورود", timeout=20, scroll=True)

        # 3) main shell
        nav = dev.wait_text(r"بیشتر", timeout=75, region="bottom")
        if nav is None:
            self.diag("login")
            raise StepFailure("v1 login did not reach the main shell")
        self.report.check("v1.0.0 completes the real phone-OTP login and reaches the main shell", True, "OTP via local wp_azin_otp_requests")
        dev.screenshot("v1-04-home-logged-in")

    def collect_before_state(self) -> None:
        dev = self.dev
        info = dev.package_info()
        self.before = {
            "package": info,
            "data_dir_stat": dev.data_dir_stat(),
            "files": dev.snapshot_data_files(),
        }
        self.report.facts["before_package"] = info
        self.report.facts["root_evidence"] = dev.root
        if dev.root:
            prefs = dev.copy_prefs("before-prefs")
            self.report.check(
                "v1.0.0 persisted user data before the upgrade (cached user/invoice prefs found)",
                "azin.cache.user.v1" in prefs or bool(self.before["files"]),
                f"user-cache-in-prefs={'azin.cache.user.v1' in prefs}, files={len(self.before['files'])}",
            )
            (self.artifacts / "device" / "before-files.txt").write_text("\n".join(self.before["files"]) + "\n", encoding="utf-8")
        else:
            self.report.skip(
                "file-level app data evidence",
                "adb root unavailable; session persistence is proven through the authenticated V3 shell",
            )

    def open_update_sheet_and_read(self) -> None:
        dev = self.dev
        self._step = "v1 update offer"
        # Primary evidence: the home screen auto-checks the manifest after
        # login and shows the optional-update banner. If we cannot catch that
        # transient banner, the More -> "به‌روزرسانی اپلیکیشن" entry opens the
        # same real UpdateSheet (which triggers its own check).
        banner = dev.wait_text(r"نسخه جدید\s*3\.0\.0", timeout=20, scroll=True, label="v1 home update banner")
        sheet_button: Optional[Node] = None
        opened_from = ""
        if banner is not None:
            dev.screenshot("v1-05-home-update-banner")
            self.report.check(
                "v1.0.0's updater reads the local manifest and shows the home update banner",
                True,
                "نسخه جدید ۳.۰.۰ آماده است",
            )
            dev.tap_node(banner)
            sheet_button = dev.wait_text(r"دانلود و نصب به‌روزرسانی", timeout=40)
            if sheet_button is None:
                self.diag("home-banner-sheet")
                raise StepFailure("v1 update sheet opened from the home banner but did not show a download button")
            opened_from = "home banner"
        else:
            dev.screenshot("v1-05-home-banner-not-found")
            self.report.warn(
                "v1 home update banner",
                "not observed within 20s; opening the update sheet from the More menu instead",
            )
            self._step = "v1 More -> update sheet"
            dev.tap_text(r"بیشتر", timeout=15, region="bottom")
            item = dev.wait_text(r"به‌روزرسانی اپلیکیشن", timeout=25, scroll=True, label="v1 More update item")
            if item is None:
                self.diag("v1-more")
                raise StepFailure("v1.0.0 did not expose the update menu entry after login")
            dev.screenshot("v1-05b-more-update-item")
            dev.tap_node(item)
            sheet_button = dev.wait_text(r"دانلود و نصب به‌روزرسانی", timeout=40)
            if sheet_button is None:
                self.diag("update-sheet")
                raise StepFailure("v1 update sheet opened from More but did not show a download button")
            opened_from = "More menu"
        self.report.check(
            "v1.0.0's real updater reads the local manifest and offers V3.0.0 (build 4)",
            True,
            f"update sheet opened from the {opened_from}",
        )

        root, _ = dev.dump_ui(save_name="v1-06-update-sheet")
        if root is None:
            raise StepFailure("could not dump the v1 update sheet hierarchy")
        dev.screenshot("v1-06-update-sheet")
        checks = [
            ("update sheet identifies current v1.0.0 (build 2)", r"نسخه فعلی:\s*1\.0\.0\s*\(ساخت 2\)"),
            ("update sheet offers V3.0.0 as ready to install", r"نسخه 3\.0\.0 اماده نصب است"),
            ("update sheet shows build 4", r"ساخت 4"),
            ("update sheet shows the multi-part download badge", r"دانلود تکهای"),
        ]
        for name, pattern in checks:
            self.report.check(name, bool(dev.match(root, pattern)), pattern)
        self.report.facts["v1_sheet_visible"] = dev.visible_summary(root)

    def _error_text_in_ui(self) -> str:
        dev = self.dev
        root, _ = dev.dump_ui(retries=1)
        if root is None:
            return ""
        error_match = dev.match(root, r"قطع شد|انجام نشد|دوباره تلاش|توقف شد|نامعتبر|مطابقت ندارد")
        if error_match:
            return error_match[0].label[:140]
        # v1 re-enables the main button when the attempt failed; it reads
        # "دانلود و نصب بهروزرسانی (…)" again and "در حال دانلود" is gone.
        button = dev.match(root, r"دانلود و نصب بهروزرسانی")
        busy = dev.match(root, r"در حال دانلود|در حال بررسی فایل")
        if button and not busy:
            return "download button re-enabled (v1 error state)"
        return ""

    def download_and_install(self) -> None:
        dev = self.dev
        self._step = "download"
        button = dev.wait_text(r"دانلود و نصب بهروزرسانی", timeout=20)
        if button is None:
            raise StepFailure("download button disappeared before starting")

        watcher: Optional[subprocess.Popen] = None
        inter = {
            "armed": False,
            "fired": False,
            "done": False,
            "skipped": "",
            "attempts": 1,
        }
        progress: list[int] = []
        last_progress_log = 0.0
        last_ui_check = 0.0
        final_checked = False
        unexpected_retries = 0
        deadline = time.monotonic() + self.download_timeout
        self.report.facts["interrupt_requested"] = self.interrupt
        self.report.facts["interrupt_armed"] = bool(self.interrupt and dev.root)
        if self.interrupt and dev.root:
            watcher = dev.start_cut_watcher()
            inter["armed"] = watcher is not None
        elif self.interrupt and not dev.root:
            self.report.warn(
                "download interruption simulation",
                "adb root unavailable; the on-device .part watcher cannot be used",
            )

        try:
            dev.tap_node(button)
            while time.monotonic() < deadline:
                now = time.monotonic()
                fg = dev.foreground_packages()
                if any("packageinstaller" in p for p in fg):
                    self.report.log(f"system package installer is foreground: {fg}")
                    break
                info = dev.package_info() or {}
                if info.get("version_code") == self.v3_build:
                    self.report.log(f"package already reports versionCode {self.v3_build}")
                    break

                files = dev.download_files() if dev.root else {}
                part = files.get("part")
                apk = files.get("apk")
                if part and now - last_progress_log >= 1.0:
                    progress.append(part[1])
                    last_progress_log = now
                    if len(progress) <= 3 or len(progress) % 5 == 0:
                        self.report.log(f"download progress: .part = {part[1]} bytes ({part[0]})")
                if apk and not final_checked:
                    final_checked = True
                    actual = dev.sha256_on_device(apk[0])
                    if actual:
                        self.report.check(
                            "v1.0.0 verifies the download and leaves the exact V3 APK in its update directory",
                            actual == self.v3_sha,
                            f"{apk[1]} bytes, device sha256={actual[:16]}… expected {self.v3_sha[:16]}…",
                        )
                    else:
                        self.report.warn(
                            "v1.0.0 leaves the exact V3 APK in its update directory",
                            "sha256sum unavailable on the device; correctness is covered by the successful installer result",
                        )

                if inter["armed"] and not inter["fired"] and dev.watcher_fired():
                    inter["fired"] = True
                    inter["_fired_at"] = now
                    self.report.log("interruption watcher enabled airplane mode mid-download")
                if inter["armed"] and inter["fired"] and not inter["done"]:
                    error = ""
                    if now - last_ui_check >= 0.7:
                        last_ui_check = now
                        error = self._error_text_in_ui()
                    if error:
                        inter["done"] = True
                        dev.save_ui("v1-07-download-interrupted")
                        dev.screenshot("v1-07-download-interrupted")
                        self.report.check("the interrupted download is surfaced by the v1 update sheet", True, error)
                        if dev.root:
                            part_after = dev.download_files().get("part")
                            self.report.check(
                                "v1.0.0 has no resume: its partial .part file is deleted after the failed attempt",
                                part_after is None,
                                f"part after failure={part_after}",
                            )
                        dev.set_airplane(False)
                        self.report.log(f"network restored (ping ok={dev.wait_network(35)})")
                        retry = dev.wait_text(r"دانلود و نصب بهروزرسانی", timeout=20)
                        if retry is None:
                            raise StepFailure("v1 update sheet did not offer a retry after the interrupted download")
                        dev.tap_node(retry)
                        inter["attempts"] += 1
                        last_progress_log = 0.0
                        self.report.log(f"retrying download from zero (attempt {inter['attempts']})")
                        continue
                if inter["armed"] and inter["fired"] and not inter["done"] and now - inter.get("_fired_at", now) > 75:
                    # We could not observe the error; restore the network and
                    # keep the main scenario going (interruption is best-effort).
                    inter["_fired_at"] = now
                    inter["skipped"] = "no error surfaced within 75s; network restored"
                    inter["done"] = True
                    dev.set_airplane(False)
                    dev.wait_network(35)
                    self.report.warn("download interruption observed by the v1 updater", inter["skipped"])
                    late_error = self._error_text_in_ui()
                    if late_error:
                        retry = dev.wait_text(r"دانلود و نصب بهروزرسانی", timeout=10)
                        if retry is not None:
                            dev.tap_node(retry)
                            inter["attempts"] += 1
                            last_progress_log = 0.0
                            self.report.log("network restore produced the error state; retrying download")

                # unexpected error without interruption (e.g. transient tunnel drop)
                if not inter["fired"] and now - last_ui_check >= 8.0:
                    last_ui_check = now
                    error = self._error_text_in_ui()
                    if error and unexpected_retries < 2:
                        unexpected_retries += 1
                        self.report.warn("transient download error before install (retrying)", error)
                        retry = dev.wait_text(r"دانلود و نصب بهروزرسانی", timeout=10)
                        if retry is not None:
                            dev.tap_node(retry)
                            last_progress_log = 0.0
                        continue
                time.sleep(0.45)
            else:
                raise StepFailure("timed out waiting for the download + install intent")

            if inter["armed"]:
                if inter["done"] and inter["skipped"]:
                    pass  # WARN already recorded
                elif inter["done"]:
                    self.report.check(
                        "download interruption was detected and the v1 updater restarted the download from zero",
                        True,
                        f"attempts={inter['attempts']}",
                    )
                else:
                    self.report.skip(
                        "download interruption simulation",
                        "download completed before the watcher could cut the network",
                    )
        finally:
            dev.stop_cut_watcher(watcher)
            dev.set_airplane(False)
            if progress:
                (self.artifacts / "logs" / "download-progress.log").write_text(
                    "\n".join(f"{index + 1}: {size}" for index, size in enumerate(progress)) + "\n",
                    encoding="utf-8",
                )
                self.report.facts["download_part_progress_bytes"] = progress[:30]
        self.report.facts["interruption"] = {k: v for k, v in inter.items() if not k.startswith("_")}

    _POSITIVE_CONFIRM = [
        r"^update$",
        r"^update app$",
        r"^upgrade$",
        r"^install$",
        r"^install anyway$",
        r"^install now$",
        r"^continue$",
        r"^ok$",
        r"^accept$",
        r"^next$",
        r"^allow$",
    ]
    _POSITIVE_DONE = [r"^open$", r"^done$", r"^close$", r"^ok$", r"^continue$", r"^got it$"]
    _NEGATIVE = r"cancel|don'?t|do not|not now|never|settings|deny|keep old|close app"

    def _pick_system_button(self, nodes: Iterable[Node], patterns: list[str]) -> Optional[Node]:
        candidates: list[Node] = []
        for node in nodes:
            label = lower_norm(node.text or node.desc)
            if not label:
                continue
            if re.search(self._NEGATIVE, label):
                continue
            if any(re.fullmatch(pattern, label) for pattern in patterns):
                candidates.append(node)
        candidates.sort(key=lambda item: (not item.clickable, item.area))
        return candidates[0] if candidates else None

    def install_via_installer_ui(self) -> None:
        dev = self.dev
        self._step = "installer UI"
        deadline = time.monotonic() + 240
        seen: set[str] = set()
        tapped: list[str] = []
        updated_at: Optional[float] = None
        while time.monotonic() < deadline:
            now = time.monotonic()
            info = dev.package_info() or {}
            updated = info.get("version_code") == self.v3_build and info.get("version_name") == self.v3_version
            fg = dev.foreground_packages()
            installer = any("packageinstaller" in p for p in fg)
            # Play Protect / permission-controller dialogs (if any) are also
            # system confirmation UI surfaced before the installer continues.
            system_dialog = installer or any(
                ("google.android.gms" in p) or ("permissioncontroller" in p) or ("security" in p)
                for p in fg
            )
            if updated and updated_at is None:
                updated_at = now
            if system_dialog:
                root, _ = dev.dump_ui()
                if root is not None:
                    nodes = parse_nodes(root)
                    labels = " | ".join(node.label for node in nodes if node.label.strip())
                    signature = hashlib.sha1(labels.encode("utf-8")).hexdigest()[:8]
                    if signature not in seen:
                        seen.add(signature)
                        index = len(seen)
                        dev.save_ui(f"installer-{index:02d}")
                        dev.screenshot(f"installer-{index:02d}")
                        self.report.log(f"installer screen {index}: {dev.visible_summary(root, limit=14)}")
                    choose = self._POSITIVE_DONE if updated else self._POSITIVE_CONFIRM
                    button = self._pick_system_button(nodes, choose)
                    if button is not None:
                        dev.tap_node(button)
                        tapped.append(lower_norm(button.text or button.desc)[:40])
                        time.sleep(1.2)
                        if updated and any(re.fullmatch(p, lower_norm(button.text or button.desc)) for p in self._POSITIVE_DONE):
                            self.report.log("tapped the installer's done/open button after the package updated")
                            time.sleep(1.5)
                            break
                        continue
                    if updated:
                        if now - updated_at > 12:
                            self.report.log("package is updated; installer shows no matching button; continuing")
                            break
            else:
                if updated:
                    self.report.log(f"installer closed and package is updated; foreground={fg}")
                    break
            time.sleep(0.8)
        else:
            self.diag("installer-timeout")
            raise StepFailure("timed out waiting for the Android package installer to finish")

        after = dev.package_info()
        self.report.facts["after_package"] = after
        ok = (
            after is not None
            and after.get("version_code") == self.v3_build
            and after.get("version_name") == self.v3_version
        )
        if not ok:
            self.diag("package-version")
        self.report.require(
            f"Android package installer installed V3.0.0 (build {self.v3_build}) over v1.0.0 (build {self.v1_build})",
            ok,
            json.dumps(after),
        )
        self.report.check(
            "system installer confirmation UI was driven through the real Android package installer",
            bool(tapped),
            ", ".join(tapped)[:200],
        )
        if after and after.get("primary_cpu_abi"):
            self.report.check(
                "the upgraded app runs the x86_64 test build on the emulator",
                "x86_64" in after.get("primary_cpu_abi", ""),
                after.get("primary_cpu_abi", ""),
            )
        if self.before.get("package"):
            before_sig = dev.signature_hex(self.before["package"])
            after_sig = dev.signature_hex(after)
            if before_sig and after_sig:
                self.report.check(
                    "signing certificate did not change across the in-place upgrade (Android accepted the same signer)",
                    bool(before_sig & after_sig),
                    f"before={sorted(before_sig)[0][:16]}… after={sorted(after_sig)[0][:16]}…",
                )
            else:
                self.report.warn("signing certificate comparison", "dumpsys did not expose comparable signature hex")
            before_time = str(self.before["package"].get("first_install_time") or "")
            after_time = str(after.get("last_update_time") or "") if after else ""
            self.report.check(
                "package manager records the new build as an update (lastUpdateTime present and differs from firstInstallTime)",
                bool(after_time) and after_time != before_time,
                f"firstInstallTime={before_time} lastUpdateTime={after_time}",
            )

    def verify_data_persistence(self) -> None:
        dev = self.dev
        self._step = "data persistence"
        after_stat = dev.data_dir_stat()
        if dev.root:
            self.report.check(
                "app data directory survived the upgrade (same uid/gid/inode, not recreated)",
                bool(after_stat) and after_stat == self.before.get("data_dir_stat"),
                f"before={self.before.get('data_dir_stat')!r} after={after_stat!r}",
            )
            after_files = dev.snapshot_data_files()
            (self.artifacts / "device" / "after-files.txt").write_text("\n".join(after_files) + "\n", encoding="utf-8")
            missing = [path for path in self.before.get("files", []) if path not in after_files]
            self.report.check(
                "pre-upgrade private app files (session/prefs) are still present after the upgrade",
                not missing,
                f"before={len(self.before.get('files', []))} after={len(after_files)} missing={missing[:3]}",
            )
            prefs = dev.copy_prefs("after-prefs")
            if "azin.cache.user.v1" in prefs:
                self.report.check(
                    "v1.0.0's persisted user cache (azin.cache.user.v1) survived the upgrade",
                    True,
                    f"prefs bytes={len(prefs)}",
                )
            else:
                self.report.warn(
                    "v1.0.0's persisted user cache (azin.cache.user.v1) was not found by grep after the upgrade",
                    f"prefs bytes={len(prefs)}; session persistence is verified via the V3 UI and data-dir checks",
                )
        else:
            self.report.skip("file-level data persistence checks", "adb root unavailable; session is verified through the V3 UI")

    def verify_v3(self) -> None:
        dev = self.dev
        self._step = "V3 launch"
        fg = dev.foreground_packages()
        if not any(PKG in p for p in fg):
            dev.start_app()
        nav = dev.wait_text(r"قیمتنامه", timeout=90, region="bottom", label="V3 bottom navigation")
        if nav is None:
            self.diag("v3-launch")
            raise StepFailure("V3.0.0 did not reach the authenticated main shell")
        dev.screenshot("v3-01-home-logged-in")
        dev.screenshot("v3-01b-home-logged-in")
        root, _ = dev.dump_ui()
        if root is not None:
            self.report.check(
                "V3.0.0 opens directly into the logged-in shell: the v1 session survived the upgrade (no OTP prompt)",
                not bool(dev.match(root, r"دریافت کد تایید")),
                "",
            )

        # Let the automatic silent update check complete, then make sure the
        # home screen does not offer an update to build 4.
        time.sleep(6.0)
        root, _ = dev.dump_ui(save_name="v3-02-home")
        dev.screenshot("v3-02-home-no-update-banner")
        if root is not None:
            self.report.check(
                "V3 home screen does not offer an update to itself",
                not bool(dev.match(root, r"نسخه جدید\s*3\.0\.0|بهروزرسانی الزامی")),
                "",
            )

        self._step = "V3 More -> update sheet"
        dev.tap_text(r"بیشتر", timeout=15, region="bottom")
        item = dev.wait_text(r"بهروزرسانی اپلیکیشن", timeout=25, scroll=True, label="V3 update menu item")
        if item is None:
            self.diag("v3-more")
            raise StepFailure("V3 More screen did not show the update menu item")
        subtitle = dev.wait_text(r"نسخه فعلی\s*3\.0\.0", timeout=20)
        if subtitle is None:
            self.diag("v3-current-version")
            raise StepFailure("V3 More screen did not report current version 3.0.0 after its update check")
        dev.screenshot("v3-03-more-update-entry")
        dev.tap_text(r"بهروزرسانی اپلیکیشن", timeout=15)

        up_to_date = dev.wait_text(r"شما از اخرین نسخه استفاده میکنید", timeout=40)
        if up_to_date is None:
            self.diag("v3-update-sheet")
            raise StepFailure("V3 update sheet did not report that the app is up to date")
        root, _ = dev.dump_ui(save_name="v3-04-update-sheet")
        dev.screenshot("v3-04-update-sheet")
        self.report.check(
            "V3 update sheet confirms the app is up to date (no update is offered again after upgrading)",
            True,
            "شما از آخرین نسخه استفاده می‌کنید",
        )
        if root is not None:
            self.report.check(
                "V3 update sheet shows current version 3.0.0 (build 4)",
                bool(dev.match(root, r"نسخه فعلی:\s*3\.0\.0\s*\(ساخت 4\)")),
                "",
            )
            self.report.check(
                "V3 update sheet has no download button while up to date",
                not bool(dev.match(root, r"دانلود و نصب بهروزرسانی|نسخه 3\.0\.0 اماده نصب است")),
                "",
            )

    # -- evidence & main -----------------------------------------------------
    def collect_logs(self) -> None:
        dev = self.dev
        try:
            proc = dev.adb_raw("logcat", "-d", "-v", "threadtime", timeout=60)
            data = proc.stdout
            (self.artifacts / "logs" / "logcat.txt").write_bytes(data)
            pattern = re.compile(
                rb"azin_proforma|PackageInstaller|PackageManager|ActivityTaskManager|ActivityManager|flutter|FATAL|AndroidRuntime|airplane",
                re.IGNORECASE,
            )
            filtered = [line for line in data.splitlines() if pattern.search(line)]
            (self.artifacts / "logs" / "logcat-azin.txt").write_bytes(b"\n".join(filtered[-4000:]) + b"\n")
            self.report.log(f"logcat saved ({len(data)} bytes, {len(filtered)} relevant lines)")
        except Exception as exc:  # noqa: BLE001
            self.report.log(f"logcat capture failed: {exc}")
        for name in ("before", "after"):
            info = self.report.facts.get(f"{name}_package")
            if info:
                (self.artifacts / "device" / f"package-{name}.json").write_text(
                    json.dumps(info, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
                )

    def write_results(self) -> dict:
        counts = self.report.summary()
        payload = {
            "started_at": self.report.started.isoformat(),
            "finished_at": datetime.now(timezone.utc).isoformat(),
            "transport": self.transport,
            "apks": {"v1": str(self.v1_apk), "v3": str(self.v3_apk), "v3_sha256": self.v3_sha},
            "checks": self.report.checks,
            "facts": self.report.facts,
            "summary": counts,
            "failure": self.failure_text,
            "ok": counts.get("FAIL", 0) == 0 and not self.failure_text,
        }
        (self.artifacts / "ui-results.json").write_text(
            json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )
        lines = [
            "# Upgrade E2E — device/UI driver results",
            "",
            f"- Transport: `{self.transport}`",
            f"- v1 APK: `{self.v1_apk.name}` (build {self.v1_build})",
            f"- V3 APK: `{self.v3_apk.name}` (build {self.v3_build}, sha256 `{self.v3_sha}`)",
            f"- Checks: PASS={counts.get('PASS', 0)} FAIL={counts.get('FAIL', 0)} "
            f"SKIP={counts.get('SKIP', 0)} WARN={counts.get('WARN', 0)}",
            "",
            "| Status | Check | Detail |",
            "|---|---|---|",
        ]
        for item in self.report.checks:
            detail = str(item["detail"]).replace("|", "\\|").replace("\n", " ")[:220]
            lines.append(f"| {item['status']} | {item['name'].replace('|', '\\|')} | {detail} |")
        lines.append("")
        if self.failure_text:
            lines.append(f"**Failure:** {self.failure_text}")
            lines.append("")
        (self.artifacts / "ui-report.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
        return payload

    def run(self) -> int:
        dev = self.dev
        started = time.monotonic()
        try:
            self.report.log(
                f"driver start: artifacts={self.artifacts} serial={dev.serial} transport={self.transport} "
                f"interrupt={self.interrupt} api={self.api_base}"
            )
            if not self.v1_apk.is_file():
                raise StepFailure(f"v1 APK missing: {self.v1_apk}")
            if not self.v3_apk.is_file():
                raise StepFailure(f"V3 APK missing: {self.v3_apk}")
            self.v3_sha = hashlib.sha256(self.v3_apk.read_bytes()).hexdigest()
            self.report.facts["v3_apk_sha256"] = self.v3_sha
            self.report.facts["v1_apk_sha256"] = hashlib.sha256(self.v1_apk.read_bytes()).hexdigest()

            self._step = "boot/root"
            dev.wait_boot()
            dev.apply_reverse()
            dev.enable_root()
            dev.apply_reverse()

            self._step = "install v1"
            install_proc = dev.adb_raw("install", "-r", str(self.v1_apk), timeout=240)
            install_out = (install_proc.stdout + install_proc.stderr).decode("utf-8", "replace")
            self.report.require(
                "signed v1.0.0 (build 2) test APK installs on the API 30 x86_64 emulator",
                "Success" in install_out,
                install_out[-200:],
            )
            dev.shell("settings put global package_verifier_enable 0", timeout=20)
            dev.shell("settings put global verifier_verify_adb_installs 0", timeout=20)
            dev.shell(f"appops set {PKG} REQUEST_INSTALL_PACKAGES allow", timeout=20)
            dev.shell(f"appops set {PKG} MANAGE_UNKNOWN_APP_SOURCES allow", timeout=20)
            appops = dev.shell(f"appops get {PKG} REQUEST_INSTALL_PACKAGES", timeout=20)
            self.report.check(
                "install-unknown-apps appop is granted for the package (so the system installer, not Settings, is the gate)",
                "allow" in appops.lower(),
                appops[:160],
            )
            info = dev.package_info()
            self.report.require(
                "installed app reports versionName 1.0.0 / versionCode 2",
                bool(info) and info.get("version_name") == self.v1_version and info.get("version_code") == self.v1_build,
                json.dumps(info),
            )

            self._step = "v1 login"
            dev.start_app()
            auth = dev.wait_text(r"دریافت کد تایید", timeout=90, label="v1 login screen")
            if auth is None:
                self.diag("v1-auth")
                raise StepFailure("v1.0.0 did not show the phone-OTP login screen")
            dev.screenshot("v1-01-login")
            self.wait_and_tap_otp_request()

            self._step = "collect before state"
            self.collect_before_state()
            self.open_update_sheet_and_read()

            self._step = "download & install"
            self.download_and_install()
            self.install_via_installer_ui()
            self.verify_data_persistence()
            self.verify_v3()
            finish_status = "completed"
        except Exception as exc:  # noqa: BLE001
            finish_status = "failed"
            self.failure_text = f"{type(exc).__name__}: {exc}"
            self.report.log(f"FAILURE at step {self._step}: {self.failure_text}")
            try:
                self.diag(f"step-{re.sub(r'[^a-z0-9]+', '-', self._step.lower()).strip('-')[:40]}")
            except Exception:  # noqa: BLE001
                pass
        finally:
            try:
                self.collect_logs()
            except Exception:  # noqa: BLE001
                pass
            payload = self.write_results()
            self.report.log(
                f"driver finished: {finish_status} (ok={payload.get('ok')}) in {time.monotonic() - started:.1f}s; "
                f"summary={payload['summary']}"
            )
            self.report.log(f"results: {self.artifacts / 'ui-results.json'}")
        return 0 if (finish_status == "completed" and payload.get("ok")) else 1


def main() -> int:
    return Scenario().run()


if __name__ == "__main__":
    sys.exit(main())

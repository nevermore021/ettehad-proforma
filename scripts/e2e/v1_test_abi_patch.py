#!/usr/bin/env python3
"""Test-only Gradle patch for the throwaway v1.0.0 worktree.

The released v1.0.0 tag hard-codes `abiFilters += ["arm64-v8a"]` and strips
lib/x86_64, so it cannot run on the x86_64 CI emulator. The upgrade E2E
workflow checks the tag out into a throwaway `git worktree`, runs this script
on that worktree's app/android/app/build.gradle.kts, builds the signed test
APK with `ORG_GRADLE_PROJECT_azinTestAbis=x86_64`, and later removes the
worktree. Tag history and release artifacts are never modified.

The script is EOL-agnostic on purpose: the v1.0.0 blob stores CRLF, while the
current branch uses LF. Exact anchors are asserted so an unexpected tag file
fails loudly instead of producing an arm64-only "test" APK.

Usage: python3 scripts/e2e/v1_test_abi_patch.py <path/to/v1/build.gradle.kts>
"""

from __future__ import annotations

import sys
from pathlib import Path

ANCHOR_PLUGINS = '''plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {'''

REPLACE_PLUGINS = '''plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// TEST-ONLY patch applied by scripts/e2e/v3_upgrade_e2e.sh to a throwaway
// v1.0.0 worktree. Mirrors the opt-in `azinTestAbis` property in the current
// build.gradle.kts so the signed v1.0.0 test APK can include x86_64 for the
// emulator while production stays arm64-v8a-only.
val testAbis: List<String> = (project.findProperty("azinTestAbis") as String?)
    ?.split(',')
    ?.map { it.trim() }
    ?.filter { it in setOf("armeabi-v7a", "arm64-v8a", "x86", "x86_64") }
    ?.distinct()
    .orEmpty()

android {'''

ANCHOR_NDK = '''        ndk {
            abiFilters += listOf("arm64-v8a")
        }'''

REPLACE_NDK = '''        ndk {
            if (testAbis.isEmpty()) {
                abiFilters += listOf("arm64-v8a")
            } else {
                abiFilters.clear()
                abiFilters += testAbis
            }
        }'''

ANCHOR_PACKAGING = '''            excludes += listOf(
                "lib/x86/**",
                "lib/x86_64/**",
                "lib/armeabi-v7a/**",
                "lib/armeabi/**",
                "lib/mips/**",
                "lib/mips64/**",
            )'''

REPLACE_PACKAGING = '''            val exclusions = mutableListOf(
                "lib/x86/**",
                "lib/armeabi-v7a/**",
                "lib/armeabi/**",
                "lib/mips/**",
                "lib/mips64/**",
            )
            if (testAbis.isEmpty()) {
                exclusions += "lib/x86_64/**"
            } else {
                listOf("armeabi-v7a", "arm64-v8a", "x86", "x86_64")
                    .filter { it !in testAbis }
                    .forEach { exclusions += "lib/$it/**" }
            }
            excludes += exclusions'''


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: v1_test_abi_patch.py <path/to/v1/build.gradle.kts>", file=sys.stderr)
        return 2
    target = Path(sys.argv[1])
    raw = target.read_bytes()
    crlf = b"\r\n" in raw
    text = raw.decode("utf-8").replace("\r\n", "\n")
    if "azinTestAbis" in text:
        print("ERROR: v1 build.gradle.kts already mentions azinTestAbis; refusing to patch twice", file=sys.stderr)
        return 1
    for anchor, replacement, name in (
        (ANCHOR_PLUGINS, REPLACE_PLUGINS, "plugins/android block"),
        (ANCHOR_NDK, REPLACE_NDK, "defaultConfig ndk abiFilters"),
        (ANCHOR_PACKAGING, REPLACE_PACKAGING, "packaging jniLibs excludes"),
    ):
        count = text.count(anchor)
        if count != 1:
            print(
                f"ERROR: expected exactly one {name} anchor in the v1.0.0 file, found {count}; "
                "the tag content is not what the E2E patch was written for",
                file=sys.stderr,
            )
            return 1
        text = text.replace(anchor, replacement)
    out = text.replace("\n", "\r\n") if crlf else text
    target.write_bytes(out.encode("utf-8"))
    print(f"patched {target} (test-only azinTestAbis override, eol={'CRLF' if crlf else 'LF'})")
    return 0


if __name__ == "__main__":
    sys.exit(main())

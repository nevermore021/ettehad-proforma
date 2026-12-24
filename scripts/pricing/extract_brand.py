# -*- coding: utf-8 -*-
"""Reproducible entry point for the Azin Proforma pricing data.

Usage (from the repository root):
    python scripts/pricing/extract_brand.py all
    python scripts/pricing/extract_brand.py azin [--pdf PATH] [--out PATH] [--report]
    python scripts/pricing/extract_brand.py newpipe [--pdf PATH] [--out PATH] [--report]
    python scripts/pricing/extract_brand.py iran-ettehad      # re-copy canonical catalog.json
    python scripts/pricing/extract_brand.py check             # run verify_catalogs.py

`azin` and `newpipe` rebuild backend/wordpress-plugin/data/catalog.<brand>.json from the
original official PDFs (kept outside the repo, see docs/PRICE_SOURCES.md; the script checks
their SHA-256 before reading). `iran-ettehad` copies the lead-owned canonical catalog.json to
catalog.iran-ettehad.json and never modifies catalog.json.
"""
from __future__ import annotations

import os
import runpy
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from pricing_common import DATA_DIR  # noqa: E402


def run(script: str):
    """Run another pricing script as __main__ with the remaining CLI args."""
    path = os.path.join(HERE, script)
    sys.argv = [path] + sys.argv[1:]
    runpy.run_path(path, run_name="__main__")


def copy_canonical():
    src = os.path.join(DATA_DIR, "catalog.json")
    dst = os.path.join(DATA_DIR, "catalog.iran-ettehad.json")
    shutil.copyfile(src, dst)
    print(f"copied canonical catalog.json -> {dst} (catalog.json untouched)")


def main():
    if len(sys.argv) < 2 or sys.argv[1] in ("-h", "--help"):
        print(__doc__)
        return
    cmd = sys.argv[1]
    sys.argv = [sys.argv[0]] + sys.argv[2:]
    if cmd == "all":
        run("extract_azin.py")
        run("extract_newpipe.py")
        copy_canonical()
        run("verify_catalogs.py")
    elif cmd == "azin":
        run("extract_azin.py")
    elif cmd == "newpipe":
        run("extract_newpipe.py")
    elif cmd == "iran-ettehad":
        copy_canonical()
    elif cmd == "check":
        run("verify_catalogs.py")
    else:
        raise SystemExit(f"unknown command {cmd!r}; use: all | azin | newpipe | iran-ettehad | check")


if __name__ == "__main__":
    main()

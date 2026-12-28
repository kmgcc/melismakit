#!/usr/bin/env python3
"""Validate release metadata before tagging or publishing."""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SEMVER = re.compile(
    r"^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)"
    r"(?:-((?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*)(?:\.(?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*))*))?"
    r"(?:\+([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$"
)


def fail(message: str) -> None:
    print(f"FAIL: {message}", file=sys.stderr)
    raise SystemExit(1)


def run(*args: str) -> str:
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()


def changelog_has(path: Path, version: str) -> bool:
    if not path.is_file():
        return False
    text = path.read_text(encoding="utf-8")
    if not re.search(rf"^## \[{re.escape(version)}\] - \d{{4}}-\d{{2}}-\d{{2}}$", text, re.M):
        return False
    if not re.search(rf"^\[{re.escape(version)}\]:\s*https?://", text, re.M):
        return False
    return True


def main() -> int:
    parser = argparse.ArgumentParser()
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--version", help="candidate version, for example 1.1.0-rc.1")
    group.add_argument("--tag", help="release tag, for example v1.1.0")
    parser.add_argument("--require-main", action="store_true", help="tag commit must be on origin/main")
    args = parser.parse_args()

    if args.tag:
        if not args.tag.startswith("v"):
            fail("tag must use the v prefix")
        version = args.tag[1:]
        tag_ref = f"refs/tags/{args.tag}"
        try:
            tag_type = run("git", "cat-file", "-t", tag_ref)
        except subprocess.CalledProcessError:
            fail(f"{args.tag} does not exist")
        if tag_type != "tag":
            fail(f"{args.tag} must be an annotated tag")
        if os.environ.get("GITHUB_EVENT_NAME") == "push" and os.environ.get("GITHUB_REF") != tag_ref:
            fail(f"workflow ref does not match {args.tag}")
        if args.require_main:
            head = run("git", "rev-parse", "HEAD")
            tagged = run("git", "rev-list", "-n", "1", tag_ref)
            if head != tagged:
                fail(f"HEAD is not the commit tagged {args.tag}")
            try:
                subprocess.run(["git", "merge-base", "--is-ancestor", head, "origin/main"], cwd=ROOT, check=True)
            except subprocess.CalledProcessError:
                fail(f"{args.tag} is not reachable from origin/main")
    else:
        version = args.version
        if version.startswith("v"):
            fail("--version takes a version number without the v prefix")

    if not SEMVER.match(version):
        fail(f"{version} is not valid SemVer")
    if not changelog_has(ROOT / "CHANGELOG.md", version):
        fail(f"CHANGELOG.md has no dated section and link definition for [{version}]")
    if not changelog_has(ROOT / "Documentation" / "en" / "CHANGELOG.md", version):
        fail(f"Documentation/en/CHANGELOG.md has no dated section and link definition for [{version}]")
    if not (ROOT / "LICENSE").read_text(encoding="utf-8").startswith("                    GNU AFFERO GENERAL PUBLIC LICENSE"):
        fail("LICENSE is not the expected GNU AGPL v3 text")
    notice = (ROOT / "NOTICE").read_text(encoding="utf-8")
    if "AGPL-3.0-only" not in notice or "AMLL" not in notice:
        fail("NOTICE is missing the AGPL or AMLL attribution")
    print(f"Release metadata OK for {version}.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

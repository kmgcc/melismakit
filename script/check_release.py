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


PUBLIC_MODULES = (
    "MelismaModel",
    "MelismaKit",
    "MelismaFormats",
    "MelismaBackground",
    "MelismaControls",
    "MelismaStage",
)


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate release metadata before tagging or publishing.")
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--version", help="candidate version, for example 1.3.0 or 1.3.0-rc.1")
    group.add_argument("--tag", help="release tag, for example v1.3.0")
    parser.add_argument("--require-main", action="store_true", help="tag commit must be on origin/main")
    parser.add_argument(
        "--require-signed-tag",
        action="store_true",
        help="require a cryptographic signature on the annotated tag (git tag -s)",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="print a pre-release rehearsal summary including working tree and existing tag status",
    )
    args = parser.parse_args()

    signature_status = "not checked (--version mode)"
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
        tag_raw = run("git", "cat-file", "tag", tag_ref)
        has_signature = "-----BEGIN PGP SIGNATURE-----" in tag_raw or "-----BEGIN SSH SIGNATURE-----" in tag_raw
        if has_signature:
            verify = subprocess.run(
                ["git", "tag", "-v", args.tag],
                cwd=ROOT,
                capture_output=True,
                text=True,
            )
            if verify.returncode == 0:
                signature_status = "signed and verified"
            else:
                signature_status = "signed (local trust/key verification unavailable or failed)"
                if args.require_signed_tag:
                    fail(f"{args.tag} signature verification failed: {verify.stderr.strip()}")
        else:
            signature_status = "unsigned annotated tag"
            if args.require_signed_tag:
                fail(f"{args.tag} is not signed; create a signed annotated tag with `git tag -s`")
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
    if not (ROOT / ".spi.yml").is_file():
        fail("missing .spi.yml at repository root")
    for module in PUBLIC_MODULES:
        if not (ROOT / "Sources" / module / "PrivacyInfo.xcprivacy").is_file():
            fail(f"missing Sources/{module}/PrivacyInfo.xcprivacy")

    if args.dry_run:
        head_sha = run("git", "rev-parse", "--short=12", "HEAD")
        branch = run("git", "rev-parse", "--abbrev-ref", "HEAD")
        dirty = bool(run("git", "status", "--porcelain"))
        tag_exists = subprocess.run(
            ["git", "rev-parse", "-q", "--verify", f"refs/tags/v{version}"],
            cwd=ROOT,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        ).returncode == 0
        print(f"Release dry-run summary for v{version}:")
        print(f"  HEAD: {head_sha} (branch: {branch}, working tree: {'dirty' if dirty else 'clean'})")
        print(f"  Tag v{version}: {'already exists' if tag_exists else 'not yet created'} ({signature_status})")
        print("  Changelogs: CHANGELOG.md & Documentation/en/CHANGELOG.md OK")
        print("  Legal & privacy: LICENSE, NOTICE, .spi.yml, and 6 PrivacyInfo.xcprivacy manifests OK")
        if dirty:
            print("  NOTE: working tree has uncommitted changes; commit before tagging.")
    else:
        print(f"Release metadata OK for {version} ({signature_status}).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

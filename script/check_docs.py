#!/usr/bin/env python3
"""Validate local Markdown links and images in public documentation.

External URLs are intentionally not fetched in CI. The check covers relative
files, directory links, and headings/anchors in Markdown files outside
generated or historical-only directories.
"""

from __future__ import annotations

import re
import sys
import unicodedata
import urllib.parse
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SKIP_DIRS = {".git", ".build", ".swiftpm", ".codex", ".local", "output", "specs"}
LINK_RE = re.compile(r"!?\[[^\]]*\]\(([^)]+)\)")
HTML_RE = re.compile(r"""<(?:img|a)\b[^>]*\b(?:src|href)=["']([^"']+)["']""", re.I)
REF_RE = re.compile(r"^\s*\[[^\]]+\]:\s*(\S+)", re.M)
HEADING_RE = re.compile(r"^\s{0,3}#{1,6}\s+(.*?)\s*#*\s*$", re.M)
HTML_ANCHOR_RE = re.compile(r"""<a\b[^>]*\bid=["']([^"']+)["']""", re.I)
FENCE_RE = re.compile(r"^(?:```|~~~).*?^(?:```|~~~)\s*$", re.M | re.S)


def markdown_files() -> list[Path]:
    roots = [
        ROOT / "README.md",
        ROOT / "README.en.md",
        ROOT / "CONTRIBUTING.md",
        ROOT / "SECURITY.md",
        ROOT / "CODE_OF_CONDUCT.md",
        ROOT / "CHANGELOG.md",
        ROOT / "AGENTS.md",
        ROOT / "CLAUDE.md",
    ]
    files = [p for p in roots if p.is_file()]
    for directory in (ROOT / "Documentation", ROOT / "Examples", ROOT / ".github"):
        if directory.is_dir():
            files.extend(p for p in directory.rglob("*.md") if p.is_file())
    return sorted({p for p in files if not any(part in SKIP_DIRS for part in p.relative_to(ROOT).parts)})


def strip_fences(text: str) -> str:
    return FENCE_RE.sub("", text)


def github_slug(heading: str) -> str:
    heading = re.sub(r"`([^`]*)`", r"\1", heading)
    heading = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", heading)
    heading = heading.strip().lower()
    out = []
    for ch in heading:
        category = unicodedata.category(ch)
        if ch in {"-", "_"} or category.startswith(("L", "N")):
            out.append(ch)
        elif ch.isspace():
            out.append("-")
    return "".join(out)


def anchors(path: Path) -> set[str]:
    text = strip_fences(path.read_text(encoding="utf-8"))
    result = set()
    seen: dict[str, int] = {}
    for match in HEADING_RE.finditer(text):
        base = github_slug(match.group(1))
        count = seen.get(base, 0)
        seen[base] = count + 1
        result.add(base if count == 0 else f"{base}-{count}")
    result.update(HTML_ANCHOR_RE.findall(text))
    return result


def targets(text: str) -> list[str]:
    text = strip_fences(text)
    text = re.sub(r"`[^`]*`", "", text)
    found = [m.group(1) for m in LINK_RE.finditer(text)]
    found += HTML_RE.findall(text)
    found += REF_RE.findall(text)
    cleaned = []
    for raw in found:
        raw = raw.strip()
        if not raw:
            continue
        if raw.startswith("<") and ">" in raw:
            raw = raw[1 : raw.index(">")]
        elif any(ch.isspace() for ch in raw):
            raw = raw.split()[0]
        cleaned.append(raw)
    return cleaned


def main() -> int:
    errors = []
    checked = 0
    cache: dict[Path, set[str]] = {}
    for source in markdown_files():
        text = source.read_text(encoding="utf-8")
        for target in targets(text):
            if target.startswith(("http://", "https://", "mailto:", "tel:", "data:")):
                continue
            if not target:
                continue
            checked += 1
            raw_path, _, raw_fragment = target.partition("#")
            path_part = urllib.parse.unquote(raw_path.split("?", 1)[0])
            fragment = urllib.parse.unquote(raw_fragment)
            target_path = source if not path_part else (source.parent / path_part).resolve()
            try:
                target_path.relative_to(ROOT.resolve())
            except ValueError:
                errors.append(f"{source.relative_to(ROOT)} -> {target}: escapes repository")
                continue
            if not target_path.exists():
                errors.append(f"{source.relative_to(ROOT)} -> {target}: missing {target_path}")
                continue
            if fragment and target_path.is_file() and target_path.suffix.lower() == ".md":
                if target_path not in cache:
                    cache[target_path] = anchors(target_path)
                if fragment not in cache[target_path]:
                    errors.append(f"{source.relative_to(ROOT)} -> {target}: missing anchor #{fragment}")

    if errors:
        print("\n".join(errors), file=sys.stderr)
        print(f"{len(errors)} broken local reference(s); {checked} references checked.", file=sys.stderr)
        return 1
    print(f"Documentation links OK: {checked} local references checked.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

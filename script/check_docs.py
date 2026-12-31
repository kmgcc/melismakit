#!/usr/bin/env python3
"""Validate local Markdown links, images, anchors, and bilingual documentation parity.

External URLs are intentionally not fetched in CI. The check covers:
1. Relative file links, directory links, and Markdown headings/anchors across public docs.
2. Bilingual pairing for split docs:
   - README.md <-> README.en.md
   - CHANGELOG.md <-> Documentation/en/CHANGELOG.md
   - Examples/MelismaPlayground/README.md <-> Examples/MelismaPlayground/README.en.md
   - Documentation/<NAME>.md <-> Documentation/en/<NAME>.md
3. Single-file bilingual completeness for root community docs:
   - CONTRIBUTING.md, SECURITY.md, CODE_OF_CONDUCT.md (both ZH & EN sections)
4. Presence of cross-language switcher links on every paired document.
5. Full index coverage in Documentation/README.md and Documentation/en/README.md.
6. Version-heading parity between CHANGELOG.md and Documentation/en/CHANGELOG.md.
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
CHANGELOG_VER_RE = re.compile(r"^## \[([^\]]+)\]", re.M)

EXPLICIT_PAIRS = [
    ("README.md", "README.en.md"),
    ("CHANGELOG.md", "Documentation/en/CHANGELOG.md"),
    ("Examples/MelismaPlayground/README.md", "Examples/MelismaPlayground/README.en.md"),
]

# Single-file bilingual root community docs: (path, zh_anchor, en_anchor)
BILINGUAL_SINGLE_FILES = [
    ("CONTRIBUTING.md", "贡献指南", "contributing"),
    ("SECURITY.md", "安全策略", "security-policy"),
    ("CODE_OF_CONDUCT.md", "行为准则", "code-of-conduct"),
]

# English-side files inside Documentation/en/ that pair with a file outside Documentation/
EN_DIR_SPECIAL = {"CHANGELOG.md"}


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


def resolved_local_targets(source: Path) -> set[Path]:
    result: set[Path] = set()
    for target in targets(source.read_text(encoding="utf-8")):
        if target.startswith(("http://", "https://", "mailto:", "tel:", "data:")):
            continue
        raw_path, _, _ = target.partition("#")
        path_part = urllib.parse.unquote(raw_path.split("?", 1)[0])
        resolved = source.resolve() if not path_part else (source.parent / path_part).resolve()
        result.add(resolved)
    return result


def check_bilingual_parity(errors: list[str], anchor_cache: dict[Path, set[str]]) -> tuple[int, int]:
    """Verify split pairs, single-file bilingual community docs, index coverage, and changelog parity."""
    pairs: list[tuple[Path, Path]] = []

    for zh_rel, en_rel in EXPLICIT_PAIRS:
        zh = ROOT / zh_rel
        en = ROOT / en_rel
        if not zh.is_file():
            errors.append(f"i18n parity: missing Chinese document {zh_rel}")
        if not en.is_file():
            errors.append(f"i18n parity: missing English document {en_rel}")
        if zh.is_file() and en.is_file():
            pairs.append((zh, en))

    # Single-file bilingual community docs at repo root
    single_ok = 0
    for rel, zh_anchor, en_anchor in BILINGUAL_SINGLE_FILES:
        path = ROOT / rel
        if not path.is_file():
            errors.append(f"i18n bilingual file: missing {rel}")
            continue
        if path not in anchor_cache:
            anchor_cache[path] = anchors(path)
        file_anchors = anchor_cache[path]
        if zh_anchor not in file_anchors:
            errors.append(f"i18n bilingual file: {rel} missing Chinese heading anchor #{zh_anchor}")
        if en_anchor not in file_anchors:
            errors.append(f"i18n bilingual file: {rel} missing English heading anchor #{en_anchor}")
        single_ok += 1

    docs_dir = ROOT / "Documentation"
    docs_en_dir = docs_dir / "en"
    if not docs_en_dir.is_dir():
        errors.append("i18n parity: missing Documentation/en/ directory")
    else:
        zh_docs = {p.name for p in docs_dir.glob("*.md") if p.is_file()}
        en_docs = {p.name for p in docs_en_dir.glob("*.md") if p.is_file()}
        en_docs_paired = en_docs - EN_DIR_SPECIAL
        for name in sorted(zh_docs - en_docs_paired):
            errors.append(f"i18n parity: Documentation/{name} has no English counterpart Documentation/en/{name}")
        for name in sorted(en_docs_paired - zh_docs):
            errors.append(f"i18n parity: Documentation/en/{name} has no Chinese counterpart Documentation/{name}")
        for name in sorted(zh_docs & en_docs_paired):
            pairs.append((docs_dir / name, docs_en_dir / name))

        # Check index coverage in both Documentation/README.md and Documentation/en/README.md
        zh_index = docs_dir / "README.md"
        en_index = docs_en_dir / "README.md"
        if zh_index.is_file():
            zh_links = resolved_local_targets(zh_index)
            for name in sorted(zh_docs - {"README.md"}):
                if (docs_dir / name).resolve() not in zh_links:
                    errors.append(f"i18n index: Documentation/README.md does not link to Documentation/{name}")
        if en_index.is_file():
            en_links = resolved_local_targets(en_index)
            for name in sorted(en_docs - {"README.md"}):
                if (docs_en_dir / name).resolve() not in en_links:
                    errors.append(f"i18n index: Documentation/en/README.md does not link to Documentation/en/{name}")

    # Every paired doc must link to its counterpart (language switcher)
    for zh, en in pairs:
        if en.resolve() not in resolved_local_targets(zh):
            errors.append(
                f"i18n switcher: {zh.relative_to(ROOT)} does not link to its English counterpart {en.relative_to(ROOT)}"
            )
        if zh.resolve() not in resolved_local_targets(en):
            errors.append(
                f"i18n switcher: {en.relative_to(ROOT)} does not link to its Chinese counterpart {zh.relative_to(ROOT)}"
            )

    # Changelog version heading parity
    ch_zh = ROOT / "CHANGELOG.md"
    ch_en = ROOT / "Documentation" / "en" / "CHANGELOG.md"
    if ch_zh.is_file() and ch_en.is_file():
        zh_versions = CHANGELOG_VER_RE.findall(ch_zh.read_text(encoding="utf-8"))
        en_versions = CHANGELOG_VER_RE.findall(ch_en.read_text(encoding="utf-8"))
        if zh_versions != en_versions:
            errors.append(
                f"i18n changelog: version headings mismatch between CHANGELOG.md ({zh_versions}) "
                f"and Documentation/en/CHANGELOG.md ({en_versions})"
            )

    return len(pairs), single_ok


def main() -> int:
    errors: list[str] = []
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

    pair_count, single_count = check_bilingual_parity(errors, cache)

    if errors:
        print("\n".join(errors), file=sys.stderr)
        print(
            f"{len(errors)} documentation/i18n error(s); {checked} references, {pair_count} bilingual pairs, "
            f"and {single_count} single-file bilingual docs checked.",
            file=sys.stderr,
        )
        return 1
    print(
        f"Documentation links & bilingual parity OK: {checked} local references, {pair_count} bilingual pairs, "
        f"and {single_count} single-file bilingual docs checked."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

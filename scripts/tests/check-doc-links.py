#!/usr/bin/env python3
"""check-doc-links.py - verify that every relative link in README.md, HOW-TO-RUN.md, docs/*.md and
readme/*.md points to an existing file, and that every #anchor matches a heading (GitHub-style
slug) in the target file.

    python3 check-doc-links.py [root]      (default: the folder above scripts/)
"""
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[2])
link_re = re.compile(r"\[[^\]]*\]\(([^)\s]+)\)")


def slugs(md: pathlib.Path) -> set:
    out = set()
    for line in md.read_text(encoding="utf-8").splitlines():
        m = re.match(r"^#{1,6}\s+(.*)", line)
        if m:
            s = m.group(1).strip().lower()
            s = re.sub(r"[^\w\- ]", "", s)      # drop punctuation, keep word chars, '-' and ' '
            out.add(s.replace(" ", "-"))
    return out


bad = 0
files = [root / "README.md", root / "HOW-TO-RUN.md", *sorted((root / "docs").glob("*.md")), *sorted((root / "readme").glob("*.md"))]
for md in files:
    for target in link_re.findall(md.read_text(encoding="utf-8")):
        if re.match(r"^[a-z]+://", target) or target.startswith("mailto:"):
            continue
        path, _, anchor = target.partition("#")
        dest = (md.parent / path).resolve() if path else md
        if not dest.exists():
            print(f"MISSING  {md.relative_to(root)} -> {target}")
            bad += 1
            continue
        if anchor and dest.suffix == ".md" and anchor not in slugs(dest):
            print(f"ANCHOR   {md.relative_to(root)} -> {target}")
            bad += 1

print(f"checked {len(files)} files, {bad} problem(s)")
sys.exit(1 if bad else 0)

#!/usr/bin/env python3
"""TOC-Check (CI-Standard WoW).

Jede .toc im Repo (ohne Bibliotheken und Build-Ausgabe) braucht ein gesetztes "## Interface:"
(Zahl, mehrere durch Komma getrennt) und ein "## Version:". Mit --tag v1.2.3 muss die Version
zum Tag passen: entweder der Platzhalter @project-version@, den der BigWigs-Packager durch den
Tag ersetzt, oder genau die Tag-Version (mit oder ohne führendes v).

    python tools/check-toc.py [--tag v1.2.3]
"""
import argparse
import re
import sys
from pathlib import Path

SKIP = {"Libs", ".release", ".git", "Nav", ".cache", "node_modules"}


def toc_files(root: Path):
    for path in sorted(root.rglob("*.toc")):
        if not SKIP.intersection(path.relative_to(root).parts):
            yield path


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--tag", help="Git-Tag des Releases, z. B. v1.2.3")
    args = parser.parse_args()

    root = Path.cwd()
    tag = args.tag.removeprefix("refs/tags/") if args.tag else None
    allowed = {"@project-version@"}
    if tag:
        allowed |= {tag, tag.removeprefix("v")}

    errors, count = [], 0
    for path in toc_files(root):
        count += 1
        rel = path.relative_to(root).as_posix()
        fields = {}
        for line in path.read_text(encoding="utf-8-sig").splitlines():
            m = re.match(r"^##\s*([^:]+?)\s*:\s*(.*?)\s*$", line)
            if m:
                fields.setdefault(m.group(1), m.group(2))
        interface = fields.get("Interface", "")
        if not re.fullmatch(r"\d{5,6}(\s*,\s*\d{5,6})*", interface):
            errors.append(f"{rel}: '## Interface' fehlt oder ist keine Zahl ({interface!r})")
        version = fields.get("Version", "")
        if not version:
            errors.append(f"{rel}: '## Version' fehlt")
        elif tag and version not in allowed:
            errors.append(f"{rel}: '## Version: {version}' passt nicht zum Tag {tag}")

    if count == 0:
        errors.append("keine .toc gefunden")
    for e in errors:
        print(f"::error::{e}")
    print(f"{count} TOC-Dateien geprüft, {len(errors)} Fehler")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())

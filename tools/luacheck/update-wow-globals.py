#!/usr/bin/env python3
"""Erzeugt tools/luacheck/wow_globals.lua aus Ketho/BlizzardInterfaceResources.

Die Liste enthält die Namen, die der Spiel-Client global bereitstellt: API-Funktionen und
Namensräume (GlobalAPI), FrameXML-Funktionen, globale Frames, Mixins und Enums. Großgeschriebene
Konstanten und GlobalStrings (z. B. CANCEL) lässt .luacheckrc über ein Muster durch.

Aufruf aus dem Repo-Wurzelordner (Python 3.8+, nur Standardbibliothek):

    python tools/luacheck/update-wow-globals.py [--branch live] [--ref <commit>]

Ohne --ref wird der neueste Stand des Branches geholt und sein Commit in die Datei geschrieben.
"""
import argparse
import json
import re
import sys
import urllib.request
from pathlib import Path

REPO = "Ketho/BlizzardInterfaceResources"
FILES = ["GlobalAPI.lua", "FrameXML.lua", "Frames.lua", "Mixins.lua", "LuaEnum.lua"]
OUT = Path(__file__).with_name("wow_globals.lua")


def fetch(url: str) -> str:
    req = urllib.request.Request(url, headers={"User-Agent": "luacheck-globals"})
    with urllib.request.urlopen(req, timeout=60) as resp:
        return resp.read().decode("utf-8")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--branch", default="live")
    parser.add_argument("--ref", help="Commit von Ketho/BlizzardInterfaceResources")
    args = parser.parse_args()

    ref = args.ref
    if not ref:
        info = json.loads(fetch(f"https://api.github.com/repos/{REPO}/commits/{args.branch}"))
        ref = info["sha"]

    names = set()
    for name in FILES:
        text = fetch(f"https://raw.githubusercontent.com/{REPO}/{ref}/Resources/{name}")
        if name == "LuaEnum.lua":
            # Nur die Wurzeltabellen (Enum, Constants, ...), deren Felder liest luacheck nicht nach.
            names.update(re.findall(r"^([A-Za-z_][A-Za-z0-9_]*)\s*=\s*\{", text, re.M))
            continue
        for entry in re.findall(r'^\s*"([^"]+)"', text, re.M):
            root = re.split(r"[.:]", entry, maxsplit=1)[0]
            if re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", root):
                names.add(root)

    lines = [
        "-- Erzeugt von tools/luacheck/update-wow-globals.py, nicht von Hand ändern.",
        f"-- Quelle: https://github.com/{REPO} (Branch {args.branch}, Commit {ref})",
        "return {",
    ]
    lines += [f'\t"{n}",' for n in sorted(names)]
    lines.append("}")
    OUT.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    print(f"{len(names)} Namen nach {OUT} geschrieben (Commit {ref[:12]})")
    return 0


if __name__ == "__main__":
    sys.exit(main())

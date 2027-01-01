#!/usr/bin/env python3
"""Update the app's committed version manifest and mobile UI fallback."""

from __future__ import annotations

import re
import sys
from pathlib import Path


VERSION_RE = re.compile(r"(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\Z")
ROOT = Path(__file__).resolve().parents[1]


def replace_once(path: Path, pattern: re.Pattern[str], replacement: str) -> None:
    text = path.read_text(encoding="utf-8")
    updated, count = pattern.subn(replacement, text, count=1)
    if count != 1:
        raise SystemExit(f"Expected exactly one app version in {path.relative_to(ROOT)}")
    path.write_text(updated, encoding="utf-8")


def main() -> None:
    if len(sys.argv) != 2 or not VERSION_RE.fullmatch(sys.argv[1]):
        raise SystemExit("Version must use strict X.Y.Z format, for example 3.1.0")
    version = sys.argv[1]

    replace_once(
        ROOT / "frontend/pubspec.yaml",
        re.compile(r"(?m)^version: [0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$"),
        f"version: {version}+1",
    )
    replace_once(
        ROOT / "frontend/lib/mobile/screen/mobile_root.dart",
        re.compile(r"(?m)(String _version = 'V )[0-9]+\.[0-9]+\.[0-9]+(';)"),
        rf"\g<1>{version}\g<2>",
    )


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Build a deterministic, data-only theme ZIP for the Compose frontend."""

import argparse
from pathlib import Path
import re
import tempfile
import xml.etree.ElementTree as ET
import zipfile

MAX_ARCHIVE = 8 * 1024 * 1024
MAX_EXPANDED = 16 * 1024 * 1024
MAX_XML = 256 * 1024
MAX_ASSET = 4 * 1024 * 1024
MAX_ENTRIES = 128
SEGMENT = re.compile(r"[A-Za-z0-9_-][A-Za-z0-9_.-]{0,80}")
ASSET_SUFFIXES = {".png", ".jpg", ".jpeg", ".webp", ".ttf", ".otf"}
BLOCKED = {"script", "iframe", "object", "embed", "webview"}


def validate_manifest(content):
    xml = content.decode("utf-8-sig")
    if "\x00" in xml or re.search(r"<!\s*(DOCTYPE|ENTITY)\b", xml, re.IGNORECASE):
        raise ValueError("DTD and XML entities are not permitted")
    parser = ET.XMLParser(target=ET.TreeBuilder(insert_pis=True))
    root = ET.fromstring(xml, parser)
    if root.tag != "theme":
        raise ValueError("theme.xml requires a <theme> root")
    if not re.fullmatch(r"[a-z0-9][a-z0-9._-]{0,63}", root.get("id", "")):
        raise ValueError("theme.xml requires a valid lowercase theme ID")
    for key in ("name", "author", "version"):
        value = root.get(key, "").strip()
        if not (1 <= len(value.encode("utf-16-le")) // 2 <= 96) or any(
            ord(ch) < 32 or 127 <= ord(ch) <= 159 for ch in value
        ):
            raise ValueError(f"theme.xml requires a valid {key}")
    todo = [(root, 1)]
    count = 0
    while todo:
        node, depth = todo.pop()
        count += 1
        if count > 2400 or depth > 32 or len(node.attrib) > 64:
            raise ValueError("theme.xml is too complex")
        if not isinstance(node.tag, str) or node.tag.startswith("{") or node.tag.lower() in BLOCKED:
            raise ValueError("Active or namespaced XML elements not permitted")
        todo.extend((child, depth + 1) for child in node)


def pack_theme(source, output):
    source, output = Path(source).resolve(strict=True), Path(output).resolve()
    if not source.is_dir() or output == source or source in output.parents:
        raise ValueError("Theme source must be a directory and output outside it")
    payloads, seen, size = [], set(), 0
    for path in sorted(source.rglob("*")):
        name = path.relative_to(source).as_posix()
        if path.is_symlink():
            raise ValueError(f"Symlinks are not allowed: {name}")
        # Keep documentation outside the runtime payload.
        if len(path.relative_to(source).parts) == 1 and name in {"README.md", "LICENSE", "LICENSE.txt", "NOTICE", "NOTICE.txt"}:
            continue
        if path.is_dir():
            if name != "assets" and not name.startswith("assets/"):
                raise ValueError(f"Unexpected directory: {name}")
            continue
        if not path.is_file():
            raise ValueError(f"Not a regular file: {name}")
        if len(name) > 192 or len(name.split("/")) > 8 or not all(SEGMENT.fullmatch(p) for p in name.split("/")):
            raise ValueError(f"Invalid asset path: {name}")
        if name != "theme.xml" and (not name.startswith("assets/") or path.suffix.lower() not in ASSET_SUFFIXES):
            raise ValueError(f"Unsupported theme file: {name}")
        if name.casefold() in seen or len(payloads) >= MAX_ENTRIES:
            raise ValueError(f"Duplicate path or too many files: {name}")
        seen.add(name.casefold())
        limit = MAX_XML if name == "theme.xml" else MAX_ASSET
        with path.open("rb") as stream:
            content = stream.read(limit + 1)
        size += len(content)
        if len(content) > limit or size > MAX_EXPANDED or not content:
            raise ValueError(f"Theme file or archive size exceeded: {name}")
        if name == "theme.xml":
            validate_manifest(content)
        payloads.append((name, content))
    if not any(name == "theme.xml" for name, _ in payloads):
        raise ValueError("No theme.xml found")

    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=output.parent, delete=False) as temp:
        staging = Path(temp.name)
    try:
        with zipfile.ZipFile(staging, "w", allowZip64=False) as archive:
            for name, content in sorted(payloads):
                entry = zipfile.ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 0))
                entry.create_system = 3
                entry.external_attr = 0o100644 << 16
                archive.writestr(entry, content, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
        if staging.stat().st_size > MAX_ARCHIVE:
            raise ValueError("Theme ZIP exceeds maximum archive size")
        staging.replace(output)
    finally:
        staging.unlink(missing_ok=True)
    return output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    try:
        print(pack_theme(args.source, args.output))
    except (OSError, ValueError, ET.ParseError) as error:
        parser.exit(2, f"{error}\n")


if __name__ == "__main__":
    main()

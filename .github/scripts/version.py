#!/usr/bin/env python3
"""Read or update the first-party CSQTTR release version."""

import argparse
from pathlib import Path
import re
import tomllib

ROOT = Path(__file__).resolve().parents[2]
COMPONENT = r"(?:0|[1-9][0-9]*)"
VERSION = re.compile(rf"{COMPONENT}\.{COMPONENT}\.{COMPONENT}")
GRADLE = ROOT / "Frontend/app/build.gradle.kts"
GRADLE_VERSION = re.compile(r'^([ \t]*versionName = ")[^"\n]+(")$', re.MULTILINE)
GRADLE_CODE = re.compile(r'^([ \t]*versionCode = )\d+$', re.MULTILINE)
CARGO_VERSION = re.compile(r'^([ \t]*version = ")[^"\n]+(")$', re.MULTILINE)
INSTALLER_VERSION = re.compile(r'^(readonly SCRIPT_VERSION=")[^"\n]+(")$', re.MULTILINE)
CRATES = ("rust-client", "ios-core", "rust-server")
INSTALLERS = ("Frontend/app/src/main/assets/deploy.sh", "Backend/side-server/deploy-side.sh")


def replace_once(contents, pattern, replacement, path):
    updated, count = pattern.subn(replacement, contents)
    if count != 1:
        raise ValueError(f"{path}: expected one version declaration, found {count}")
    return updated


def set_version(version, code):
    gradle = GRADLE.read_text()
    updates = {GRADLE: replace_once(gradle, GRADLE_VERSION, rf"\g<1>{version}\2", GRADLE)}
    if code is not None:
        updates[GRADLE] = replace_once(updates[GRADLE], GRADLE_CODE, rf"\g<1>{code}", GRADLE)

    for crate in CRATES:
        manifest = ROOT / "Backend" / crate / "Cargo.toml"
        contents = manifest.read_text()
        package = tomllib.loads(contents)["package"]
        # Change only [package], leaving dependency and compatibility versions intact.
        package_section, next_section, remainder = contents.partition("\n[")
        updates[manifest] = (
            replace_once(package_section, CARGO_VERSION, rf"\g<1>{version}\2", manifest)
            + next_section + remainder
        )
        lock = manifest.with_name("Cargo.lock")
        if lock.is_file():
            root_package = re.compile(
                rf'(^\[\[package\]\]\nname = "{re.escape(package["name"])}"\nversion = ")[^"\n]+(")$',
                re.MULTILINE,
            )
            updates[lock] = replace_once(lock.read_text(), root_package, rf"\g<1>{version}\2", lock)

    for installer in INSTALLERS:
        path = ROOT / installer
        updates[path] = replace_once(path.read_text(), INSTALLER_VERSION, rf"\g<1>{version}\2", path)

    for path, contents in updates.items():
        path.write_text(contents)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version", nargs="?", help="New version in X.Y.Z format. Omit to read the current version.")
    parser.add_argument("--version-code", type=int, help="Override the Android versionCode for a signed release.")
    args = parser.parse_args()
    if args.version_code is not None and (not args.version or not 1 <= args.version_code <= 2_100_000_000):
        parser.error("--version-code requires a version and an integer from 1 to 2100000000")
    version = args.version
    if version is None:
        match = GRADLE_VERSION.search(GRADLE.read_text())
        version = match.group(0).split('"')[1] if match else ""
    if not VERSION.fullmatch(version):
        parser.error("version must use X.Y.Z with no leading zeroes, for example 3.0.0")
    if args.version is not None:
        set_version(version, args.version_code)
    print(version)


if __name__ == "__main__":
    main()

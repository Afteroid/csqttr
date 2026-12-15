#!/usr/bin/env python3
"""Build CSQTTR and collect the resulting files in Output/."""

import argparse
import json
import os
from pathlib import Path, PureWindowsPath
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parent
BACKEND = ROOT / "Backend"
FRONTEND = ROOT / "Frontend"
OUTPUT = ROOT / "Output"
ABIS = ("arm64-v8a", "armeabi-v7a", "x86_64")
IOS_TARGETS = ("aarch64-apple-ios", "aarch64-apple-ios-sim", "x86_64-apple-ios")
WSL_INSTALL = "https://learn.microsoft.com/windows/wsl/install"


def run(*command, cwd=ROOT, env=None):
    subprocess.run(command, cwd=cwd, env=env, check=True)


def capture(*command, cwd=ROOT):
    return subprocess.check_output(command, cwd=cwd)


def wsl_text(data):
    if data.startswith((b"\xff\xfe", b"\xfe\xff")):
        return data.decode("utf-16").strip()
    if b"\0" in data:
        return data.decode("utf-16-le").strip()
    return data.decode("utf-8-sig").strip()


def through_wsl(argv):
    try:
        version_rows = wsl_text(capture("wsl.exe", "--list", "--verbose"))
    except (OSError, subprocess.CalledProcessError):
        version_rows = ""
    distros = []
    for line in version_rows.splitlines():
        # The state and header are localized. WSL separates the columns with padding.
        match = re.fullmatch(r"\s*(\*)?\s*(.+?)\s{2,}.+?\s+2\s*", line)
        if match:
            distros.append((not bool(match[1]), match[2]))
    if not distros:
        raise ValueError(f"Install a WSL 2 Linux distribution before building. Run wsl --install.\n{WSL_INSTALL}")

    checkout = PureWindowsPath(str(ROOT))
    share = checkout.drive.lstrip("\\").split("\\")
    if len(share) == 2 and share[0].lower() in {"wsl$", "wsl.localhost"}:
        distro = next((name for _, name in distros if name.lower() == share[1].lower()), None)
        if distro is None:
            raise ValueError(f"The checkout's distribution must use WSL 2.\n{WSL_INSTALL}")
        linux_root = "/" + "/".join(checkout.parts[1:])
    else:
        _, distro = min(distros, key=lambda row: row[0])
        linux_root = wsl_text(capture("wsl.exe", "--distribution", distro, "--exec", "wslpath", "-a", "-u", str(ROOT)))
    run("wsl.exe", "--distribution", distro, "--cd", linux_root, "--exec",
        "bash", "-lc", 'exec python3 build.py "$@"', "build.py", *argv)


def copy_artifact(source, directory):
    directory.mkdir(parents=True, exist_ok=True)
    artifact = directory / source.name
    shutil.copy2(source, artifact)
    print(artifact.relative_to(ROOT), flush=True)


def android_core(abis):
    sdk = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT")
    ndk = os.environ.get("ANDROID_NDK_HOME") or os.environ.get("ANDROID_NDK_ROOT")
    if not ndk and sdk:
        ndk = str(Path(sdk) / "ndk" / "28.2.13676358")
    if not ndk or not (Path(ndk) / "source.properties").is_file():
        raise ValueError("Set ANDROID_NDK_HOME to an installed Linux Android NDK r28c. See BUILDING.md.")
    env = os.environ.copy()
    with tempfile.TemporaryDirectory(prefix="csqttr-ndk-", dir="/tmp") as temp:
        ndk_path = Path(ndk).resolve()
        if any(char.isspace() for char in str(ndk_path)):
            # The LuaJIT makefiles split the compiler path on whitespace.
            alias = Path(temp) / "ndk"
            alias.symlink_to(ndk_path, target_is_directory=True)
            ndk_path = alias
        env.update(ANDROID_NDK_HOME=str(ndk_path), ANDROID_NDK_ROOT=str(ndk_path))
        run("bash", BACKEND / "rust-client/build_android_wsl.sh", *abis, env=env)
    for abi in abis:
        copy_artifact(FRONTEND / "app/src/main/jniLibs" / abi / "libclient.so", OUTPUT / "android-core" / abi)


def android(args):
    android_core(args.abis)
    platforms = dict(zip(ABIS, ("android-arm64", "android-arm", "android-x64")))
    flutter_options = [
        "build", "aar", "--no-profile",
        "--debug" if args.variant == "debug" or args.test else "--no-debug",
        "--release" if args.variant == "release" else "--no-release",
        "--target-platform=" + ",".join(platforms[abi] for abi in args.abis),
    ]
    if args.frame_timing:
        flutter_options.append("--dart-define=CSQTT_FRAME_TIMING=true")
    run("flutter", *flutter_options, cwd=FRONTEND / "flutter_ui")
    options = [f"-Pcsqtt.abis={','.join(args.abis)}", "-Pcsqtt.flutterUi=true"]
    if args.flutter_preview:
        options.extend([
            "-Pcsqtt.debugApplicationIdSuffix=.flutterdev",
            "-Pcsqtt.debugAppLabel=CSQTTR Flutter Preview",
            "-Pcsqtt.debugVersionNameSuffix=",
        ])
    if args.preview:
        options.extend([
            "-Pcsqtt.compactApk=true",
            "-Pcsqtt.debugApplicationIdSuffix=.preview",
            "-Pcsqtt.debugAppLabel=CSQTTR Preview",
            f"-Pcsqtt.debugVersionNameSuffix={args.preview}",
        ])
    tasks = [":app:testDebugUnitTest"] if args.test else []
    tasks.append(f":app:assemble{args.variant.capitalize()}")
    run("bash", "gradlew", "--no-daemon", *tasks, *options, cwd=FRONTEND)

    apks = FRONTEND / "app/build/outputs/apk" / args.variant
    metadata = json.loads((apks / "output-metadata.json").read_text(encoding="utf-8"))
    names = {element["outputFile"] for element in metadata["elements"]}
    if not names or not all((apks / name).is_file() for name in names):
        raise ValueError("Gradle did not produce the expected APKs.")
    destination = OUTPUT / "android" / ("flutter-preview" if args.flutter_preview else args.variant)
    for name in sorted(names):
        copy_artifact(apks / name, destination)
    for stale in destination.glob("app-*.apk"):
        if stale.name not in names:
            stale.unlink()


def rust_build(crate, target, binary, category):
    target_dir = ROOT / "build" / crate
    lock = [] if crate == "ios-core" else ["--locked"]
    run("cargo", "build", "--release", *lock, "--target", target, "--target-dir", target_dir,
        cwd=BACKEND / crate)
    copy_artifact(target_dir / target / "release" / binary, OUTPUT / category / target)


def rust_host():
    compiler = capture("rustc", "-vV").decode()
    return next(line.removeprefix("host: ") for line in compiler.splitlines() if line.startswith("host: "))


def check_ios():
    run("cargo", "check", "--release", cwd=BACKEND / "ios-core")


def server_cores(*, tests=False, diagnostics=False):
    options = ["--tests" if tests else "--no-tests"]
    if diagnostics:
        options.append("--diagnostics")
    run("bash", BACKEND / "rust-server/build_linux.sh", *options)


def parse_abis(value):
    abis = tuple(dict.fromkeys(part.strip() for part in value.split(",")))
    if not abis or any(abi not in ABIS for abi in abis):
        raise argparse.ArgumentTypeError(f"Expected a comma-separated selection from {', '.join(ABIS)}")
    return abis


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    targets = parser.add_subparsers(dest="target", required=True)
    for name, description in (
        ("all", "build all artifacts supported by this host"),
        ("android", "build the native core and Android APKs"),
        ("android-core", "build Android native libraries"),
        ("client", "build the desktop Rust client for the host"),
        ("server", "build the Rust server for the Linux host"),
        ("server-cores", "build the three Linux musl server binaries using Zig"),
        ("ios", "build device and simulator static libraries on macOS"),
        ("ios-check", "check the iOS library on the host"),
    ):
        target = targets.add_parser(name, help=description)
        if name in {"all", "android", "android-core"}:
            target.add_argument("--abis", type=parse_abis, default=ABIS, help="comma-separated Android ABIs")
        if name in {"all", "android"}:
            target.add_argument("--variant", choices=("debug", "release"), default="debug")
            target.add_argument("--test", action="store_true", help="run Android unit tests")
            preview = target.add_mutually_exclusive_group()
            preview.add_argument("--preview", metavar="SUFFIX", help="build a preview APK, e.g. --preview=-abcdef123456")
            preview.add_argument("--flutter-preview", action="store_true", help="build the Flutter migration preview")
            target.add_argument("--frame-timing", action="store_true", help="log frame timings in the Flutter preview")
        if name == "server-cores":
            checks = target.add_mutually_exclusive_group()
            checks.add_argument("--tests", action="store_true", help="run server checks before cross-compiling")
            checks.add_argument("--no-tests", action="store_false", dest="tests", help="build without server checks (default)")
            target.set_defaults(tests=False)
            target.add_argument("--diagnostics", action="store_true", help="enable server diagnostics")
    args = parser.parse_args()
    if (getattr(args, "preview", None) or getattr(args, "flutter_preview", False)) and args.variant != "debug":
        parser.error("Preview APKs require the debug variant")
    if getattr(args, "frame_timing", False) and not args.flutter_preview:
        parser.error("--frame-timing requires --flutter-preview")

    if os.name == "nt":
        through_wsl(sys.argv[1:])
        return

    linux = sys.platform.startswith("linux")
    mac = sys.platform == "darwin"
    if not (linux or mac):
        raise ValueError("Use Linux, Windows with WSL 2, or macOS.")
    if args.target in {"android", "android-core", "server", "server-cores"} and not linux:
        raise ValueError(f"{args.target} requires Linux or WSL 2.")
    if args.target == "ios" and not mac:
        raise ValueError("Building iOS libraries requires macOS and Xcode. Use ios-check on Linux or WSL 2.")

    if args.target == "android" or (args.target == "all" and linux):
        android(args)
    if args.target == "android-core":
        android_core(args.abis)
    if args.target in {"client", "all"}:
        rust_build("rust-client", rust_host(), "client", "client")
    if args.target == "server" or (args.target == "all" and linux):
        rust_build("rust-server", rust_host(), "csqtt", "server")
    if args.target == "server-cores":
        server_cores(tests=args.tests, diagnostics=args.diagnostics)
    if args.target == "all" and linux:
        server_cores()
    if args.target == "ios" or (args.target == "all" and mac):
        for target in IOS_TARGETS:
            rust_build("ios-core", target, "libcsqttr_ios_core.a", "ios")
    if args.target == "ios-check" or (args.target == "all" and linux):
        check_ios()


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
    except (OSError, ValueError) as error:
        sys.exit(f"Build failed: {error}")

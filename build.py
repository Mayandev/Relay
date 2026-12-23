"""Build signed, architecture-specific Relay disk images on macOS."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parent
assets = root / "Resources"
source = root / "Source"
version = plistlib.loads((assets / "Info.plist").read_bytes())["CFBundleShortVersionString"]


def run(*args, **kwargs):
    subprocess.run(args, check=True, **kwargs)


def distribution_options():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--notarize", nargs=2, metavar=("IDENTITY", "PROFILE"),
                        help="Sign with a Developer ID Application identity and submit both DMGs to Apple using a notarytool Keychain profile.")
    options = parser.parse_args()
    if not options.notarize:
        return None
    identity, profile = options.notarize
    identities = subprocess.check_output(["security", "find-identity", "-v", "-p", "codesigning"], text=True)
    if not identity.startswith("Developer ID Application: ") or f'"{identity}"' not in identities:
        parser.error("A valid Developer ID Application signing identity and private key are required.")
    if not profile.strip():
        parser.error("A notarytool Keychain profile is required.")
    for tool in ("notarytool", "stapler"):
        run("xcrun", "--find", tool, stdout=subprocess.DEVNULL)
    return identity, profile


def sign_code(path):
    if distribution:
        run("codesign", "--force", "--options", "runtime", "--timestamp", "--sign", distribution[0], path)
    else:
        run("codesign", "--force", "--sign", "-", path)


def notarize(dmg, identity, profile):
    run("codesign", "--timestamp", "--sign", identity, dmg)
    result = subprocess.check_output([
        "xcrun", "notarytool", "submit", dmg, "--keychain-profile", profile,
        "--wait", "--output-format", "json"], text=True)
    submission = json.loads(result)
    if submission.get("status") != "Accepted":
        raise RuntimeError(f"Apple notarization failed for {dmg.name}: {submission}")
    run("xcrun", "stapler", "staple", dmg)
    run("xcrun", "stapler", "validate", dmg)
    run("codesign", "--verify", "--strict", dmg)
    run("spctl", "--assess", "--type", "open", "--context", "context:primary-signature", dmg)


def build(stage, arch):
    package = stage / arch
    app = package / "Relay.app"
    contents = app / "Contents"
    resources = contents / "Resources"
    bridge = resources / "CursorBridge"
    helpers = contents / "Helpers"
    executable = contents / "MacOS/Relay"
    for directory in [bridge, helpers, executable.parent]:
        directory.mkdir(parents=True)
    chip = "Apple 芯片" if arch == "arm64" else "Intel"
    guide = package / "安装说明.txt"
    signing = ("本包使用 Developer ID 签名并经 Apple 公证。" if distribution else
               "本包使用本地签名，尚未经过 Apple 公证。若出现“未打开 Relay”，请点“完成”。确认安装包来源可信且未经改动后，前往“系统设置 → 隐私与安全性”，在 Relay 旁点“仍要打开”，再确认打开。")
    guide.write_text((assets / guide.name).read_text().format(chip=chip, version=version, signing=signing))
    shutil.copy(assets / "Info.plist", contents)
    for asset in assets.iterdir():
        if asset.name == "Welcome.png":
            run("sips", "-Z", "1040", "-s", "format", "jpeg", "-s", "formatOptions", "88",
                asset, "--out", resources / "Welcome.jpg")
        elif asset.suffix in (".icns", ".png"):
            shutil.copy(asset, resources)
        elif asset.suffix == ".lproj":
            shutil.copytree(asset, resources / asset.name)
    for file in ("bridge.mjs", "LICENSE"):
        shutil.copy(root / "CursorBridge" / file, bridge)
    for file in ("index.mjs", "native-session.mjs"):
        shutil.copy(stage / "node_modules/@magpie-community/opencode-cursor-auth" / file, bridge)
    shutil.copy(stage / "followup-stop", helpers)
    run("swiftc", "-Osize", "-whole-module-optimization", "-target", f"{arch}-apple-macos14.0",
        *sorted(source.glob("*.swift")), "-o", executable)
    sign_code(app)
    run("codesign", "--verify", "--strict", "--deep", app)
    run("lipo", executable, "-verify_arch", arch)
    dmg = stage / f"Relay-{version}-{arch}.dmg"
    build_dmg(str(dmg), "Relay", settings={
        "format": "ULMO",
        "size": "24m",
        "files": [str(app), str(guide)],
        "symlinks": {"Applications": "/Applications"},
        "hide": [guide.name],
        "background": str(root / "Installer/background.png"),
        "window_rect": ((240, 170), (580, 334)),
        "icon_locations": {app.name: (145, 167), "Applications": (435, 167)},
        "icon_size": 112,
        "text_size": 14,
        "create_hook": lambda mount, _: run("codesign", "--verify", "--strict", "--deep", Path(mount) / app.name),
    })
    if distribution:
        notarize(dmg, *distribution)
    run("hdiutil", "verify", "-quiet", dmg)
    return dmg


distribution = distribution_options()
with tempfile.TemporaryDirectory(dir=root) as temp:
    stage = Path(temp)
    dependencies = stage / "packaging"
    run(sys.executable, "-m", "pip", "install", "--disable-pip-version-check", "--only-binary=:all:",
        "--target", dependencies, "dmgbuild==1.6.5", "ds-store==1.3.1", "mac-alias==2.2.2")
    sys.path.insert(0, str(dependencies))
    from dmgbuild import build_dmg

    for file in ("package.json", "package-lock.json"):
        shutil.copy(root / "CursorBridge" / file, stage)
    run("npm", "ci", "--ignore-scripts", "--no-audit", "--no-fund", cwd=stage)
    arches = ["arm64", "x86_64"]
    for arch in arches:
        run("swiftc", "-O", "-target", f"{arch}-apple-macos14.0", source / "Gateway.swift",
            root / "StopHook.swift", "-o", stage / f"stop-{arch}")
    run("lipo", "-create", *(stage / f"stop-{arch}" for arch in arches), "-output", stage / "followup-stop")
    sign_code(stage / "followup-stop")
    images = [build(stage, arch) for arch in arches]
    for dmg in images:
        os.replace(dmg, root / "landing" / dmg.name)

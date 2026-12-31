#!/usr/bin/env python3

import argparse
import hashlib
import os
import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
BRAND = REPO / "assets/brand"
LARGE = BRAND / "app/omniwm-app-icon.svg"
SMALL = BRAND / "app/omnispace-app-icon-small.svg"
TINY = BRAND / "app/omnispace-app-icon-16.svg"
ICON_PACKAGE = BRAND / "app/AppIcon.icon"
STATUS = BRAND / "status/omniwm-status-template.svg"
MANIFEST = BRAND / "manifest.sha256"
MASTER = BRAND / "app/omniwm-app-icon-1024.png"
ICNS = REPO / "Resources/AppIcon.icns"
STATUS_PDF = REPO / "Sources/OmniWM/Resources/OmniWMStatusTemplate.pdf"
LAUNCH_PDF = REPO / "Sources/OmniWM/Resources/OmniWMLaunchLockup.pdf"
SOCIAL_PREVIEW = REPO / ".github/social-preview.png"
MARK_LAYERS = ("1 Ring Back.svg", "2 Sun.svg", "3 Tiles.svg", "4 Ring and Moon.svg")
RESULTS = (MASTER, ICNS, STATUS_PDF, LAUNCH_PDF, SOCIAL_PREVIEW)
# The name in the social preview is in the system font, whose letters differ a little between macOS versions.
ALLOWED_DIFFERENCE = {SOCIAL_PREVIEW: 0.01}


def require_tool(name):
    found = shutil.which(name)
    if not found:
        raise SystemExit(f"Required tool is unavailable: {name}")
    return found


def render(source, destination, width, height, *options):
    environment = {**os.environ, "SOURCE_DATE_EPOCH": "0", "TZ": "UTC"}
    subprocess.run(
        [
            require_tool("rsvg-convert"),
            f"--width={width}",
            f"--height={height}",
            f"--output={destination}",
            *options,
            source,
        ],
        check=True,
        env=environment,
    )


def render_pdf(source, destination, points):
    size = f"{points}pt"
    render(source, destination, size, size, "--format=pdf", f"--page-width={size}", f"--page-height={size}")


def drawing(pixels):
    if pixels <= 16:
        return TINY
    return SMALL if pixels <= 64 else LARGE


def write_icns(directory, destination):
    iconset = directory / "AppIcon.iconset"
    iconset.mkdir()
    for points in (16, 32, 128, 256, 512):
        for scale, suffix in ((1, ""), (2, "@2x")):
            pixels = points * scale
            render(drawing(pixels), iconset / f"icon_{points}x{points}{suffix}.png", pixels, pixels)
    subprocess.run([require_tool("iconutil"), "--convert", "icns", "--output", destination, iconset], check=True)


def write_launch_mark(directory, destination):
    layers = "".join((ICON_PACKAGE / "Assets" / name).read_text(encoding="utf-8") for name in MARK_LAYERS)
    mark = directory / "mark.svg"
    mark.write_text(
        f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024">{layers}</svg>', encoding="utf-8"
    )
    # The app draws this PDF into another one, which loses the transparency of gradients but not of a picture.
    render(mark, directory / "mark.png", 1024, 1024)
    page = directory / "launch.svg"
    page.write_text(
        '<svg xmlns="http://www.w3.org/2000/svg" width="192" height="192">'
        '<image width="192" height="192" href="mark.png"/></svg>',
        encoding="utf-8",
    )
    render_pdf(page, destination, 192)


def write_social_preview(directory, destination):
    icon = LARGE.read_text(encoding="utf-8").replace("<svg ", '<svg x="60" y="120" ', 1)
    icon = icon.replace('width="1024" height="1024"', 'width="400" height="400"', 1)
    source = directory / "social-preview.svg"
    source.write_text(
        '<svg xmlns="http://www.w3.org/2000/svg" width="1280" height="640">'
        '<rect width="1280" height="640" fill="#F5F5F7"/>'
        f"{icon}"
        '<text x="490" y="355" font-family="system-ui" font-weight="600" font-size="96" fill="#1D1956">'
        "OmniSpaceWM</text></svg>",
        encoding="utf-8",
    )
    render(source, destination, 1280, 640)


def manifest():
    sources = [LARGE, SMALL, TINY, STATUS, *(path for path in ICON_PACKAGE.rglob("*") if path.is_file())]
    return "".join(
        f"{hashlib.sha256(path.read_bytes()).hexdigest()}  {path.relative_to(REPO)}\n"
        for path in sorted([*sources, *RESULTS])
        if path.name != ".DS_Store" and path.is_file()
    )


def generate(root):
    def target(path):
        destination = root / path.relative_to(REPO)
        destination.parent.mkdir(parents=True, exist_ok=True)
        return destination

    with tempfile.TemporaryDirectory(prefix="omnispace-brand-") as raw:
        directory = Path(raw)
        render(LARGE, target(MASTER), 1024, 1024)
        write_icns(directory, target(ICNS))
        render_pdf(STATUS, target(STATUS_PDF), 18)
        write_launch_mark(directory, target(LAUNCH_PDF))
        write_social_preview(directory, target(SOCIAL_PREVIEW))


def pixels(picture, directory):
    bitmap = directory / "picture.bmp"
    subprocess.run(
        [require_tool("sips"), "-s", "format", "bmp", picture, "--out", bitmap], check=True, capture_output=True
    )
    data = bitmap.read_bytes()
    start = struct.unpack_from("<I", data, 10)[0]
    width, height, _, depth = struct.unpack_from("<iiHH", data, 18)
    return (width, abs(height), depth), data[start:]


def same_picture(first, second, allowed, directory):
    first_shape, first_pixels = pixels(first, directory)
    second_shape, second_pixels = pixels(second, directory)
    if first_shape != second_shape:
        return False
    width, height, depth = first_shape
    changed = {
        index // (depth // 8)
        for index, (one, other) in enumerate(zip(first_pixels, second_pixels))
        if abs(one - other) > 32
    }
    return len(changed) <= width * height * allowed


def same_result(first, second, allowed, directory):
    if first.read_bytes() == second.read_bytes():
        return True
    if first.suffix != ".icns":
        return same_picture(first, second, allowed, directory)
    sets = []
    for name, icon in (("first", first), ("second", second)):
        iconset = directory / f"{name}.iconset"
        subprocess.run([require_tool("iconutil"), "--convert", "iconset", "--output", iconset, icon], check=True)
        sets.append({path.name: path for path in iconset.iterdir()})
    return sets[0].keys() == sets[1].keys() and all(
        same_picture(path, sets[1][name], allowed, directory) for name, path in sets[0].items()
    )


def differences():
    found = []
    with tempfile.TemporaryDirectory(prefix="omnispace-brand-check-") as raw:
        root = Path(raw)
        generate(root)
        for path in RESULTS:
            name = path.relative_to(REPO)
            if not path.is_file():
                found.append(f"{name} is missing")
                continue
            with tempfile.TemporaryDirectory(dir=root) as scratch:
                if not same_result(path, root / name, ALLOWED_DIFFERENCE.get(path, 0.001), Path(scratch)):
                    found.append(f"{name} does not match its drawing")
    if not MANIFEST.is_file() or MANIFEST.read_text(encoding="utf-8") != manifest():
        found.append(f"{MANIFEST.relative_to(REPO)} does not match the files")
    return found


def main():
    parser = argparse.ArgumentParser(
        description="Make every brand file from the drawings in assets/brand.", allow_abbrev=False
    )
    parser.add_argument("--check", action="store_true", help="compare with the files in the repository, change nothing")
    if parser.parse_args().check:
        found = differences()
        for difference in found:
            print(difference, file=sys.stderr)
        raise SystemExit(1 if found else 0)
    generate(REPO)
    MANIFEST.write_text(manifest(), encoding="utf-8")


if __name__ == "__main__":
    main()

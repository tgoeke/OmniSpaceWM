#!/usr/bin/env python3

import hashlib
import os
import shutil
import subprocess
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


def write_icns(directory):
    iconset = directory / "AppIcon.iconset"
    iconset.mkdir()
    for points in (16, 32, 128, 256, 512):
        for scale, suffix in ((1, ""), (2, "@2x")):
            pixels = points * scale
            render(drawing(pixels), iconset / f"icon_{points}x{points}{suffix}.png", pixels, pixels)
    subprocess.run([require_tool("iconutil"), "--convert", "icns", "--output", ICNS, iconset], check=True)


def write_launch_mark(directory):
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
    render_pdf(page, LAUNCH_PDF, 192)


def write_social_preview(directory):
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
    render(source, SOCIAL_PREVIEW, 1280, 640)


def write_manifest():
    sources = [LARGE, SMALL, TINY, STATUS, *(path for path in ICON_PACKAGE.rglob("*") if path.is_file())]
    results = [MASTER, ICNS, STATUS_PDF, LAUNCH_PDF, SOCIAL_PREVIEW]
    lines = [
        f"{hashlib.sha256(path.read_bytes()).hexdigest()}  {path.relative_to(REPO)}\n"
        for path in sorted([*sources, *results])
        if path.name != ".DS_Store"
    ]
    MANIFEST.write_text("".join(lines), encoding="utf-8")


def main():
    with tempfile.TemporaryDirectory(prefix="omnispace-brand-") as raw:
        directory = Path(raw)
        render(LARGE, MASTER, 1024, 1024)
        write_icns(directory)
        render_pdf(STATUS, STATUS_PDF, 18)
        write_launch_mark(directory)
        write_social_preview(directory)
    write_manifest()


if __name__ == "__main__":
    main()

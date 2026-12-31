import hashlib
import json
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ICON_PACKAGE = ROOT / "assets/brand/app/AppIcon.icon"
OLD_ARTWORK = {
    "52152e9034104d5d",
    "6f0ee0b95bd4be5c",
    "401a8aae43301369",
}

LISTED = [
    ".github/social-preview.png",
    "Resources/AppIcon.icns",
    "Sources/OmniWM/Resources/OmniWMLaunchLockup.pdf",
    "Sources/OmniWM/Resources/OmniWMStatusTemplate.pdf",
    "assets/brand/app/AppIcon.icon/Assets/1 Ring Back Tinted.svg",
    "assets/brand/app/AppIcon.icon/Assets/1 Ring Back.svg",
    "assets/brand/app/AppIcon.icon/Assets/2 Sun Tinted.svg",
    "assets/brand/app/AppIcon.icon/Assets/2 Sun.svg",
    "assets/brand/app/AppIcon.icon/Assets/3 Tiles Tinted.svg",
    "assets/brand/app/AppIcon.icon/Assets/3 Tiles.svg",
    "assets/brand/app/AppIcon.icon/Assets/4 Ring and Moon Tinted.svg",
    "assets/brand/app/AppIcon.icon/Assets/4 Ring and Moon.svg",
    "assets/brand/app/AppIcon.icon/icon.json",
    "assets/brand/app/omnispace-app-icon-16.svg",
    "assets/brand/app/omnispace-app-icon-small.svg",
    "assets/brand/app/omniwm-app-icon-1024.png",
    "assets/brand/app/omniwm-app-icon.svg",
    "assets/brand/status/omniwm-status-template.svg",
]


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def icns_kinds(data):
    if len(data) < 8 or struct.unpack(">4sI", data[:8]) != (b"icns", len(data)):
        raise ValueError("not a complete icns file")
    kinds, offset = set(), 8
    while offset < len(data):
        if len(data) - offset < 8:
            raise ValueError(f"incomplete entry at byte {offset}")
        kind, length = struct.unpack(">4sI", data[offset : offset + 8])
        if not 8 <= length <= len(data) - offset:
            raise ValueError(f"entry of {length} bytes at byte {offset}")
        kinds.add(kind.decode("ascii"))
        offset += length
    return kinds


def layer_images(value):
    if isinstance(value, dict):
        for key, item in value.items():
            if key == "image-name":
                yield item
            elif key == "image-name-specializations":
                yield from (entry["value"] for entry in item)
            else:
                yield from layer_images(item)
    elif isinstance(value, list):
        for item in value:
            yield from layer_images(item)


class BrandAssetTests(unittest.TestCase):
    def test_generated_files_match_the_manifest(self):
        listed = []
        for line in (ROOT / "assets/brand/manifest.sha256").read_text().splitlines():
            expected, name = line.split("  ", 1)
            listed.append(name)
            self.assertEqual(digest(ROOT / name), expected, f"{name}: run Scripts/generate-brand-assets.py")
        self.assertEqual(sorted(listed), LISTED)

    def test_icns_has_every_size(self):
        kinds = icns_kinds((ROOT / "Resources/AppIcon.icns").read_bytes())
        for name, options in {
            "16": {"icp4", "ic04"},
            "16 at 2x": {"ic11"},
            "32": {"icp5", "ic05"},
            "32 at 2x": {"ic12"},
            "128": {"ic07"},
            "128 at 2x": {"ic13"},
            "256": {"ic08"},
            "256 at 2x": {"ic14"},
            "512": {"ic09"},
            "512 at 2x": {"ic10"},
        }.items():
            self.assertTrue(kinds & options, f"no icon of {name} in {sorted(kinds)}")

    def test_malformed_icns_is_refused(self):
        for entry in (
            struct.pack(">4sI", b"ic07", 0),
            struct.pack(">4sI", b"ic07", 7),
            struct.pack(">4sI", b"ic07", 9),
            b"ic07",
        ):
            with self.assertRaises(ValueError):
                icns_kinds(struct.pack(">4sI", b"icns", 8 + len(entry)) + entry)
        for data in (b"", b"icns", struct.pack(">4sI", b"icns", 100)):
            with self.assertRaises(ValueError):
                icns_kinds(data)

    def test_status_symbol_is_one_plain_shape(self):
        root = ET.parse(ROOT / "assets/brand/status/omniwm-status-template.svg").getroot()
        self.assertEqual([element.tag.rsplit("}", 1)[-1] for element in root.iter()], ["svg", "path"])
        self.assertEqual(set(root[0].attrib), {"d"})

    def test_icon_layers_are_exactly_the_files_in_use(self):
        used = set(layer_images(json.loads((ICON_PACKAGE / "icon.json").read_text())))
        present = {path.name for path in (ICON_PACKAGE / "Assets").iterdir() if path.name != ".DS_Store"}
        self.assertEqual(used, present)

    def test_tiles_stay_apart_in_the_smallest_icon(self):
        pixel = 824 / 14
        for name in ("3 Tiles.svg", "3 Tiles Tinted.svg"):
            drawing = (ICON_PACKAGE / "Assets" / name).read_text()
            tiles = []
            for index in range(3):
                outline = re.search(rf'<clipPath id="c{index}"><path d="([^"]+)"', drawing).group(1)
                numbers = [float(number) for number in re.findall(r"[\d.]+", outline)]
                tiles.append((numbers[::2], numbers[1::2]))
            left, upper, lower = tiles
            self.assertGreaterEqual(min(upper[0] + lower[0]) - max(left[0]), pixel, name)
            self.assertGreaterEqual(min(lower[1]) - max(upper[1]), pixel, name)

    def test_every_layer_has_a_tinted_drawing(self):
        for group in json.loads((ICON_PACKAGE / "icon.json").read_text())["groups"]:
            for layer in group["layers"]:
                styles = {entry.get("appearance") for entry in layer["image-name-specializations"]}
                self.assertEqual(styles, {None, "tinted"}, layer["name"])

    def test_old_artwork_is_not_packaged(self):
        for directory in ("Resources", "Sources/OmniWM"):
            for path in (ROOT / directory).rglob("*"):
                if path.is_file():
                    self.assertNotIn(digest(path)[:16], OLD_ARTWORK, path)

    @unittest.skipUnless(shutil.which("xcrun"), "requires Xcode")
    def test_layered_icon_compiles_with_our_layers(self):
        with (ROOT / "Info.plist").open("rb") as file:
            self.assertEqual(plistlib.load(file)["CFBundleIconName"], "AppIcon")
        script = (ROOT / "Scripts/package-app.sh").read_text()
        self.assertLess(script.index("xcrun actool"), script.index("Resources/AppIcon.icns"))
        with tempfile.TemporaryDirectory() as raw:
            subprocess.run(
                ["xcrun", "actool", ICON_PACKAGE, "--compile", raw, "--app-icon", "AppIcon"]
                + ["--platform", "macosx", "--target-device", "mac", "--minimum-deployment-target", "26.0"]
                + ["--output-partial-info-plist", f"{raw}/icon.plist"],
                check=True,
                capture_output=True,
            )
            catalog = subprocess.run(
                ["xcrun", "assetutil", "--info", f"{raw}/Assets.car"], check=True, capture_output=True, text=True
            ).stdout
        self.assertIn("Ring and Moon", catalog)
        self.assertNotIn("Terracotta", catalog)
        self.assertNotIn("Outline", catalog)


@unittest.skipUnless(
    all(shutil.which(tool) for tool in ("rsvg-convert", "iconutil", "sips")), "requires macOS and rsvg-convert"
)
class BrandGeneratorTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.copy = Path(scratch.name).resolve()
        for name in [*LISTED, "assets/brand/manifest.sha256", "Scripts/generate-brand-assets.py"]:
            (self.copy / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / name, self.copy / name)

    def run_generator(self, *arguments):
        def state():
            return {
                path: (path.stat().st_mtime_ns, digest(path)) for path in self.copy.rglob("*") if path.is_file()
            }

        before = state()
        result = subprocess.run(
            [sys.executable, self.copy / "Scripts/generate-brand-assets.py", *arguments],
            capture_output=True,
            text=True,
        )
        self.assertEqual(state(), before, "the files changed")
        return result

    def rewrite_manifest(self):
        lines = (f"{digest(self.copy / name)}  {name}\n" for name in LISTED)
        (self.copy / "assets/brand/manifest.sha256").write_text("".join(lines))

    def test_unknown_arguments_are_refused(self):
        for arguments in (["--verify"], ["--chec"], ["--check", "more"]):
            self.assertEqual(self.run_generator(*arguments).returncode, 2, arguments)

    def test_check_accepts_the_files_in_the_repository(self):
        result = self.run_generator("--check")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_check_accepts_another_encoding_of_the_same_picture(self):
        for name in LISTED:
            if name.endswith(".pdf"):
                with (self.copy / name).open("ab") as file:
                    file.write(b"% other\n")
        for name in ("assets/brand/app/omniwm-app-icon-1024.png", "Resources/AppIcon.icns"):
            path = self.copy / name
            data = path.read_bytes()
            if path.suffix == ".png":
                note = b"tEXtnote\0other"
                chunk = struct.pack(">I", len(note) - 4) + note + struct.pack(">I", zlib.crc32(note))
                path.write_bytes(data[:33] + chunk + data[33:])
            else:
                extra = struct.pack(">4sI", b"info", 8)
                path.write_bytes(data[:4] + struct.pack(">I", len(data) + 8) + data[8:] + extra)
        self.rewrite_manifest()
        result = self.run_generator("--check")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_check_reports_changed_drawings(self):
        for name in ("omniwm-app-icon.svg", "omnispace-app-icon-16.svg"):
            path = self.copy / "assets/brand/app" / name
            path.write_text(path.read_text().replace("</svg>", '<path d="M0 0H1024V400H0Z"/></svg>'))
        status = self.copy / "assets/brand/status/omniwm-status-template.svg"
        status.write_text(status.read_text().replace("M17.95 6.5", "M17.95 7.5"))
        self.rewrite_manifest()
        result = self.run_generator("--check")
        self.assertEqual(result.returncode, 1, result.stderr)
        for name in (
            ".github/social-preview.png",
            "Resources/AppIcon.icns",
            "Sources/OmniWM/Resources/OmniWMStatusTemplate.pdf",
            "assets/brand/app/omniwm-app-icon-1024.png",
        ):
            self.assertIn(name, result.stderr)
        self.assertNotIn("OmniWMLaunchLockup.pdf", result.stderr)

    def test_check_reports_a_missing_file_and_an_old_manifest(self):
        (self.copy / "Sources/OmniWM/Resources/OmniWMLaunchLockup.pdf").unlink()
        layer = self.copy / "assets/brand/app/AppIcon.icon/icon.json"
        layer.write_text(layer.read_text() + "\n")
        result = self.run_generator("--check")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("OmniWMLaunchLockup.pdf", result.stderr)
        self.assertIn("assets/brand/manifest.sha256", result.stderr)


if __name__ == "__main__":
    unittest.main()

import hashlib
import json
import plistlib
import re
import shutil
import struct
import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ICON_PACKAGE = ROOT / "assets/brand/app/AppIcon.icon"
OLD_ARTWORK = {
    "52152e9034104d5d",
    "6f0ee0b95bd4be5c",
    "401a8aae43301369",
}


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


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
        listed = set()
        for line in (ROOT / "assets/brand/manifest.sha256").read_text().splitlines():
            expected, name = line.split("  ", 1)
            listed.add(name)
            self.assertEqual(digest(ROOT / name), expected, f"{name}: run Scripts/generate-brand-assets.py")
        for name in (
            "Resources/AppIcon.icns",
            "Sources/OmniWM/Resources/OmniWMStatusTemplate.pdf",
            "Sources/OmniWM/Resources/OmniWMLaunchLockup.pdf",
        ):
            self.assertIn(name, listed)

    def test_icns_has_every_size(self):
        data = (ROOT / "Resources/AppIcon.icns").read_bytes()
        kinds, offset = set(), 8
        while offset < len(data):
            kind, length = struct.unpack(">4sI", data[offset : offset + 8])
            kinds.add(kind.decode("ascii"))
            offset += length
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


if __name__ == "__main__":
    unittest.main()

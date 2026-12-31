# OmniSpaceWM brand assets

The SVG files are the source. Edit them, then make every other file from the repository root:

```sh
python3 Scripts/generate-brand-assets.py
```

To find files that no longer match their drawing, without changing anything, add `--check`. It compares the pictures, not the bytes, because other versions of macOS and `librsvg` write the same picture differently. For the same reason it allows small differences: in 0.1% of the pixels, and in 1% for the social preview, which shows the name in the system font. Every file must also match `manifest.sha256` exactly.

It needs Xcode and `rsvg-convert`, which `make setup` puts in `.cache/flake-tools/bin`. Add that folder to your `PATH`.

| Drawing | Used for |
| --- | --- |
| `app/omniwm-app-icon.svg` | The app icon from 128 pixels |
| `app/omnispace-app-icon-small.svg` | The app icon at 32 and 64 pixels |
| `app/omnispace-app-icon-16.svg` | The app icon at 16 pixels |
| `app/AppIcon.icon` | The layers for the light, dark, clear and tinted styles of macOS. `Scripts/package-app.sh` compiles them into the app. Open it in Icon Composer to see the styles. The launch screen uses the same layers. The files that end with `Tinted` are for the clear and tinted styles, where only brightness counts |
| `status/omniwm-status-template.svg` | The menu bar symbol. It has one color, and macOS adapts it to the menu bar. Keep the straight edges on whole points, so that it stays sharp on every display, and the ring clear of the left tile at 14 pixels |

The first three drawings go into `Resources/AppIcon.icns`. macOS shows the layers instead where it can, also at small sizes. At size 16 the icon is then 14 pixels wide. Keep the gaps between the tiles at least one of these pixels wide, or the tiles run together.

Beside the mark, the name is written as OmniSpaceWM in the system font.

File names that begin with `omniwm` come from OmniWM, the app that OmniSpaceWM is based on. `web/` is the artwork of OmniWM for its website in `website/`, and is unchanged.

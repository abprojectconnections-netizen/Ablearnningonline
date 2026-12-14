# AB LEARNING brand assets

Approved direction (Dec 2026): **option 1** of the logo board (blue on navy) is
the primary logo, **option 2** is the light-background version.

| Use | Asset |
|---|---|
| Full logo (login, splash, e-mail, marketing) | `logo/ab_learning_logo_dark*.png`, `logo/ab_learning_logo_light*.png` |
| App icon 192–1024 px (A+B + cap on navy, no text) | `svg/app_icon_rounded.svg`, `svg/app_icon_fullbleed.svg`, `png/app_icon_*.png` |
| Favicon 16–48 px (bold "AB") | `svg/favicon.svg`, `png/favicon_*.png`, `../web/favicon.ico` |
| Android launcher (adaptive + legacy) | `android/res/` → copy into `android/app/src/main/res/` |
| Android Play Store | `android/play_store_512.png` |
| iOS | `ios/AppIcon.appiconset/` → replace `ios/Runner/Assets.xcassets/AppIcon.appiconset/` |

Already wired into the app: `web/` (favicon.ico/svg/png, PWA icons, maskable
icons, apple-touch-icon, manifest colours), `windows/runner/resources/app_icon.ico`
and `assets/branding/app_icon.png` (the `BrandMark` widget on splash/login).
The repo has no `android/` or `ios/` folder yet; once `flutter create
--platforms=android,ios .` adds them, copy the two folders above in.

## Notes

- The icon and favicon are redrawn as vectors (`svg/`) from the approved logo,
  simplified for small sizes as agreed (no brain/circuit/book detail). The "B"
  and favicon "AB" use Inter Black outlines (SIL Open Font License).
- The full logos are cropped from the 1536×1024 logo-board JPEG, so they are only
  ~300×510 px (`@2x` is an upscale). Replace them with the designer's original
  high-resolution or vector files when available.
- Colours: navy `#00102E`/`#0A2257`, blue `#4FB6FF` → `#1F7BFF` → `#1746C9`,
  white `#F5F8FF`.

## Regenerate

```sh
pip install cairosvg fonttools pillow
python3 branding/generate_icons.py --source-jpg path/to/logo-board.jpg
```

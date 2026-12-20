# Changelog

## 1.2 — 2026-12-20

- New look: seamless title bar, controls in glass panels (Liquid Glass on macOS 26, a blurred
  material before), backdrop that follows light/dark mode. The photo takes the space between the
  panels and is never covered by them. In full screen the panels fade out after 2.5 s without
  mouse movement and the photo takes the whole screen.
- The thumbnail strip floats above the controls and is only as wide as its thumbnails.
- Markup palette at the top: preset colour chips plus a colour well, line width only for shapes
  and font controls only for text, icon buttons for Clear and Save.
- In a narrow window the panels drop secondary buttons (rotate, actual size, loupe; undo/redo and
  colour presets in markup) instead of widening the window.
- Preview strip thumbnails are decoded directly at thumbnail size (ImageIO downsampling) instead of
  decoding the full image: faster and far less memory on large photos and RAW; EXIF orientation is
  now applied, so rotated photos show upright in the strip.
- Photos are decoded in the background and the previous/next photo is prefetched, so navigation
  no longer blocks on large JPEG/HEIC/RAW files.
- Preview strip rebuilt on NSCollectionView: only visible thumbnails are created and decoded, so
  folders with thousands of files stay fast; thumbnails refresh after rotate, crop and markup.
- Markup: one colour for shapes and text (there were two colour wells), the selected tool is
  highlighted, Return finishes the text being typed.
- Fixed: Backspace/Delete while editing the font size or slideshow interval moved the photo to
  the Trash. The font size and interval fields are wide enough for their values.
- Fixed: opening a file through a symlinked path (e.g. /tmp, /var) showed the folder's first file
  and could open a second window for the same folder.
- Version and build number come from the latest git tag and commit count (`make_dmg.sh`).
- `make_dmg.sh` builds a universal binary with only the Command Line Tools (each architecture
  separately, joined with `lipo`).
- CI runs on macOS 15 and macOS 26.
- `set_default.sh` uses `NSWorkspace.setDefaultApplication` and verifies the result: the old
  LaunchServices call was silently ignored on macOS 26. `revert` cannot be done from a script on
  macOS 26 and now prints manual steps.

## 1.1 — 2026-12-19

### Editing
- Undo/Redo for document edits: rotate (EXIF orientation), delete to Trash (restores from Trash),
  and overwrites (markup flatten, crop). Undo stack per window (20 steps), temp backups cleaned on exit.
- Crop tool (View → Crop Image, ⌘K): selection with corner handles, move & resize, pixel dimensions
  shown in the window title, Enter to apply, Esc to cancel.
- Export As (File → Export As): JPEG (quality slider), PNG, HEIC.
- Text annotations: double-click to edit existing text, drag to move, separate text color, font and
  size pickers.

### Viewing & UX
- Zoom percentage indicator in the bottom bar; zoom step configurable in Settings (default 15%).
- Keyboard shortcuts: +/−/0 zoom, R/L rotate, I inspector, / shortcuts help.
- Preview strip: wheel scrolls horizontally, thumbnail tooltips show file names.
- Slideshow progress bar; video time indicator (current / total).
- Context menu: Copy Image, Copy Path, Copy File Name, Show in Finder, Open With…, Delete.
- Drag & drop files into the window (folder routing: same folder → current window, other → new window).
- Fullscreen with auto-hiding bars; double-click toggles fullscreen for photos and videos;
  in fullscreen video ←/→ seek ±5s, Space toggles playback.
- Trackpad gestures: swipe prev/next, pinch zoom around cursor, rotate 90°.

### System integration
- Open Recent menu with Clear Menu; last viewed file restored on launch; window frame autosave.
- Settings: language (RU/EN/System, Russian by default), theme (System/Light/Dark), zoom step,
  default slideshow interval, preview strip default, slideshow shuffle/repeat/crossfade.
- Automatic window tabbing disabled; AppKit-injected Window/View menu items localized (RU/EN),
  tiling items (“Move & Resize”, “Fill”) removed.
- Help → Keyboard Shortcuts window; About dialog with version and credits.
- `set_default.sh` script (make QuMeV the default image viewer; `revert` restores Preview).

### Packaging & quality
- Universal binary (arm64 + x86_64) in a drag-to-Applications DMG (built with `diskutil image`,
  `hdiutil` fallback).
- Optional Developer ID signing and notarization through env vars
  (`CODE_SIGN_IDENTITY`, `NOTARY_PROFILE`); ad-hoc fallback for local use.
- Automated tests (Swift Testing): localization key parity, EXIF rotation math, folder listing
  (non-recursive, images only), sorting, markup renderer, shortcuts window, menu language switching,
  system menu localization.
- Code split: `Main.swift`, `Markup.swift`, `Crop.swift`, `L10n.swift`.

## 1.0 — 2026-12-19

- Core photo/video viewer with folder navigation (arrow keys, mouse halves, preview strip),
  slideshow with interval selector, lossless EXIF rotation, zoom/actual size/loupe, delete to Trash,
  markup panel (shapes, text, colors, undo/redo), inspector popover, multi-window per folder,
  drag & drop, fullscreen with auto-hiding bars, context menu, crossfade transitions,
  video poster thumbnails, slideshow options (shuffle, repeat, crossfade), RAW and extra image
  formats, EN/RU localization, app icon.

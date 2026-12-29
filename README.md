# AuDeluxe

Native macOS tracker-module music player, WAV converter, and Finder Quick Look previewer for classic Amiga audio formats (MOD, S3M, XM, IT, MED, and 19 more).

[![Download Latest Release](https://img.shields.io/github/v/release/GINNOV/AuDeluxe?label=Download%20Latest%20Release&style=for-the-badge&color=2ea043)](https://github.com/GINNOV/AuDeluxe/releases/latest) [![Changelog](https://img.shields.io/badge/Changelog-What's%20New-0969da?style=for-the-badge)](CHANGELOG.md) [![ginnov.github.io](https://img.shields.io/badge/Website-ginnov.github.io-6e40c9?style=for-the-badge)](https://ginnov.github.io)

![AuDeluxe player window](docs/screenshot.png)

## Install

Requires **macOS 14 or later**. Download the latest universal (Apple silicon & Intel) DMG from [Releases](https://github.com/GINNOV/AuDeluxe/releases/latest) and drag **AuDeluxe** into **Applications**.

Because the app is not notarized with Apple, macOS may block the first launch — remove quarantine with `xattr -rc "/Applications/AuDeluxe.app"` or drag it onto [Sentinel](https://github.com/alienator88/Sentinel) (**Unquarantine** only, not self-sign). Once installed, updates are built in via **AuDeluxe → Check for Updates…**.

## Want to build or tweak the code yourself?

Give this to your coding agent to get AuDeluxe built and running locally if you want to massage the code yourself:

```text
Clone https://github.com/GINNOV/AuDeluxe and build and run AuDeluxe.xcodeproj (scheme AuDeluxe, macOS 14+). The pinned universal libopenmpt library is already bundled in Libraries/ so no Homebrew setup is needed. Run the test suite to verify, and let me know when it's ready to edit.
```

## More in the Amiga Suite

Part of the open-source Amiga tools collection at [ginnov.github.io](https://ginnov.github.io):

| Project | What it does |
| --- | --- |
| [ADFinder](https://github.com/GINNOV/ADFinder) | Finder-style macOS manager for Amiga ADF and HDF disk images |
| [PixDeluxe](https://github.com/GINNOV/PixDeluxe) | macOS viewer, browser & batch converter for Amiga IFF/ILBM/PBM images |
| [IFFViewer](https://github.com/GINNOV/IFFViewer) | Finder thumbnails & Spacebar Quick Look previews for Amiga IFF images |
| [AmigaPlayground](https://github.com/GINNOV/AmigaPlayground) | Native macOS 68k assembly IDE with local AI & emulator integration |
| [AmigaROMExplorer](https://github.com/GINNOV/AmigaROMExplorer) | macOS Amiga Kickstart ROM & firmware atlas with local ROM matching |
| [AmigaLoginScreen](https://github.com/GINNOV/AmigaLoginScreen) | Classic Kickstart boot screens as macOS wallpaper & lock screen |
| [send2adf](https://github.com/GINNOV/send2adf) | Lightweight C CLI to package files into bootable ADF disk images |
| [swiftlibIFF](https://github.com/GINNOV/swiftlibIFF) | Memory-safe Swift Package for decoding Amiga IFF/ILBM/PBM images |
| [aMiLa](https://github.com/GINNOV/aMiLa) | Amiga 68k AI fine-tuning suite, dataset corpus & vAmigaWeb MCP server |
| [amiga-tutorials](https://github.com/GINNOV/amiga-tutorials) | Amiga 68k assembly tutorials & starter project |

## Links & License

- [Supported formats](formatypes.md) · [More screenshots & info](https://ginnov.github.io/littlethings/amiga/audeluxe_learnmore.html) · [CHANGELOG.md](CHANGELOG.md) · [Releases](https://github.com/GINNOV/AuDeluxe/releases/latest) · [LICENSE](LICENSE)

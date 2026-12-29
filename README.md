# AuDeluxe

Native macOS tracker-module music player, WAV converter, and Finder Quick Look previewer for classic Amiga audio formats (MOD, S3M, XM, IT, MED, and 19 more).

[![Download Latest Release](https://img.shields.io/github/v/release/GINNOV/AuDeluxe?label=Download%20Latest%20Release&style=for-the-badge&color=2ea043)](https://github.com/GINNOV/AuDeluxe/releases/latest) [![Changelog](https://img.shields.io/badge/Changelog-What's%20New-0969da?style=for-the-badge)](CHANGELOG.md)

![AuDeluxe player window](docs/screenshot.png)

## Install

Requires **macOS 14 or later**. Download the latest universal (Apple silicon & Intel) DMG from [Releases](https://github.com/GINNOV/AuDeluxe/releases/latest) and drag **AuDeluxe** into **Applications**.

Because the app is not notarized with Apple, macOS may block the first launch — remove quarantine with `xattr -rc "/Applications/AuDeluxe.app"` or drag it onto [Sentinel](https://github.com/alienator88/Sentinel) (**Unquarantine** only, not self-sign). Once installed, updates are built in via **AuDeluxe → Check for Updates…**.

## Want to build or tweak the code yourself?

Give this to your coding agent to get AuDeluxe built and running locally if you want to massage the code yourself:

```text
Clone https://github.com/GINNOV/AuDeluxe and build and run AuDeluxe.xcodeproj (scheme AuDeluxe, macOS 14+). The pinned universal libopenmpt library is already bundled in Libraries/ so no Homebrew setup is needed. Run the test suite to verify, and let me know when it's ready to edit.
```

## Links & License

- [Supported formats](formatypes.md) · [More screenshots & info](https://ginnov.github.io/littlethings/amiga/audeluxe_learnmore.html) · [CHANGELOG.md](CHANGELOG.md) · [Releases](https://github.com/GINNOV/AuDeluxe/releases/latest) · [LICENSE](LICENSE)

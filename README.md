# RinkSide Launcher

The RinkSide launcher, its setup program and the game installer, written in
Rust, for **Windows and Linux**. The launcher and setup are
[Tauri 2](https://tauri.app) apps whose windows are HTML/CSS/JS. The installer
has no window.

RinkSide does not ship any game files. The installer builds the game from a
disc image you own.

| Program | What it does |
|---|---|
| `rinkside-setup` (`RinkSide-Setup.exe`) | The one file players download: downloads RinkSide into a folder they choose, adds shortcuts, opens it |
| `rinkside` (`RinkSide.exe`) | The launcher: install the game from your own disc, play online, profile, friends, settings, self-updates |
| `nhl-legacy-builder` | The installer the launcher runs behind its Install page: checks the disc image, copies the game off it, lays down the port, unpacks the archives |

## Layout

```
crates/core      shared: settings (launcher.json), server API, roster and picture
                 packs, updates, the game's settings file, starting the game
crates/builder   nhl-legacy-builder, with its own XDVDFS (.iso) reader
crates/launcher  the launcher; ui/ is its window, src/app.rs what it does
crates/setup     the setup; ui/ is its window (the launcher's look), src/install.rs
                 the download and shortcuts
build.ps1        Windows build (and, with -Linux, the Linux build in WSL)
build-linux.sh   the Linux programs (run on Ubuntu 22.04)
setup-linux.sh   one time: makes Ubuntu 22.04+ (native or WSL) ready for build-linux.sh
docs/launcher.md how the code works, crate by crate and file by file
```

## Building

Rust 1.92 or newer.

```powershell
powershell -ExecutionPolicy Bypass -File build.ps1          # Windows
powershell -ExecutionPolicy Bypass -File build.ps1 -Linux   # also Linux
```

Windows programs land in `target\release`; the launcher and setup draw with the
system's WebView2 (part of Windows 10 and 11).

`-Linux` runs `build-linux.sh` in the Ubuntu 22.04 WSL distro `rinkside-jammy`
(`-Distro` picks another; set it up once with `setup-linux.sh`) and copies the
programs to `target\linux`:

- `rinkside` and `rinkside-setup` are AppImages. WebKitGTK, GTK and libsoup are
  inside them, so they run on SteamOS and Bazzite, which don't have them. From
  the system they take glibc 2.35+, the graphics drivers, fontconfig, freetype
  and harfbuzz, which every desktop has. The launcher is named `rinkside`, the
  name setup, shortcuts and self-update use.
- `nhl-legacy-builder` is a plain program (glibc 2.35+).

On a Linux machine (Ubuntu 22.04 or newer), run `bash setup-linux.sh` once as
your own user (it asks for sudo for the packages), then `./build-linux.sh`. A plain `cargo build` on
Linux needs the `-dev` packages of `webkit2gtk-4.1` and `libsoup-3.0`, and the
result needs them installed to run. macOS builds on a Mac only.

## Server

The launcher talks to the RinkSide server set in `crates/core/src/config.rs`
(`DEFAULT_SERVER`). On first run, a `server.txt` next to the launcher names a
different server, and the `server` entry in `launcher.json` keeps it. Windows launchers update
from `/updates/manifest.json`, Linux ones from `/updates/linux/manifest.json`.
The setup downloads `/updates/download/RinkSide.zip` or
`/updates/download/RinkSide-linux.tar.gz`.

## Linux

The game stays a Windows program. The launcher runs it through the newest
Steam Proton it finds (numbered releases ahead of Experimental, including
GE-Proton in `compatibilitytools.d` and other Steam libraries), or the system
`wine`. Settings > Linux picks another one. The prefix lives in
`~/.local/share/RinkSide/prefix`; settings and saves in
`~/.config/NHLLegacyOnline` (owner-only, it holds the session).

The installer runs natively. Only its last step, unpacking the game's `.big`
archives, uses the Windows unpacker through the same Proton or wine, unless the
payload carries native `extract_big_cli` and `quickbms` builds.

Run from an AppImage, the launcher's own file is the AppImage (its install
folder and self-update live beside it), and the programs it starts (the game,
the installer, the browser) get the system's GTK, not the AppImage's
(`launch::outside_appimage`).

## Design review

- Launcher: `NHLLAUNCHER_DEMO=1` fills every page with sample data (no server
  or install needed); `NHLLAUNCHER_TAB=<page>` opens a page.
- Setup: `RINKSIDE_SETUP_SCREEN=form|working|installed|error` shows that screen
  with sample text.
- The launcher's `ui/` folder also renders in any Chromium browser given a
  stand-in for `window.__TAURI__` (`window.RS_PREVIEW`, see the top of `app.js`).

## License

MIT. See [LICENSE](LICENSE). The Archivo font is under the SIL Open Font
License (`ui/assets/fonts/OFL.txt`).

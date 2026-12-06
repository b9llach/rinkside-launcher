# RinkSide launcher, setup and installer: how the code works

The crates of this repository, file by file. The release pipeline that packages and
publishes these programs, the update and pack formats they read, and the player-PC layout
are documented in the game repository (rinkside15/Rinkside), `documentation/launcher-and-release.md`;
a game release builds this repository at the commit its `release/launcher.ref` pins.

## Where is ...

| Concept or task | File and symbol |
|---|---|
| Launcher settings file (`launcher.json`) load/save | `crates/core/src/config.rs`: `Config::load`, `Config::save` |
| Where settings/saves live (config dir, prefix dir) | `crates/core/src/paths.rs`: `config_dir`, `data_dir`, `prefix_dir` |
| Per-account save folder passed to the game | `Config::save_dir` (`config.rs`), used by `launch::start_game` |
| Environment variables the game is started with | `crates/core/src/launch.rs`: `game_env`; online extras in `crates/launcher/src/app.rs`: `App::start_game` |
| Starting the game (Windows direct, Linux via Proton/Wine) | `launch::start_game`, `runner::Runner::command` |
| Proton / Wine discovery and choice (Linux) | `crates/core/src/runner.rs`: `detect_all`, `resolve`, `proton_rank` |
| AppImage environment cleanup for child programs | `launch::outside_appimage`, `appimage_cleanup` |
| Self-update (manifest, download, swap) | `crates/core/src/updater.rs`: `run_update`, `channel`, `clean_old_files` |
| Which release a launcher folder holds | `updater::release_version`, `updater::packaged_release` |
| Roster pack and picture pack apply/sync | `crates/core/src/packs.rs`: `read_pack`, `apply_roster_pack`, `sync_roster_pack`, `sync_art_packs`, `remove_roster_pack`, `remove_art_packs` |
| Roster pack binary format | `packs::read_pack` (magic `NHLRPAK1`), produced by `tools/roster_pack.py` / `tools/art_pack.py` |
| HTTP client used for the server | `crates/core/src/http.rs`: `request`, `get_to`, `retrying`, `download_to` |
| The game's own settings file (`nhl_enhancements.ini`) | `crates/core/src/game_settings.rs`: `GameSettings` |
| Microphone list for voice chat setting | `crates/core/src/audio_devices.rs`: `microphones` |
| Move the install to another folder | `crates/core/src/mover.rs`: `target_for`, `move_install` |
| Launcher behaviour (what every button does) | `crates/launcher/src/app.rs`: `App::call` (actions) and `App::tick` |
| View state sent to the window | `crates/launcher/src/view.rs`: `View` |
| Launcher entry point, first-run `server.txt`, legacy rename | `crates/launcher/src/main.rs`: `main` |
| Running the installer and parsing its output | `crates/launcher/src/installer.rs`: `start`, `InstallState::take_line` |
| Background job helper | `crates/launcher/src/jobs.rs`: `Job<T>` |
| Profile page data mapping, ranks | `crates/launcher/src/profile.rs`: `profile`, `recent_games`, `rank_index` |
| Launcher window (HTML/CSS/JS) | `crates/launcher/ui/index.html`, `app.js`, `styles.css`, `theme-boot.js` |
| Installer (disc image -> install) | `crates/builder/src/install.rs`: `run`; `main.rs` (CLI) |
| XDVDFS (.iso) reader | `crates/builder/src/xdvdfs.rs`: `DiscImage` |
| Setup (the one file players download) | `crates/setup/src/main.rs`, `crates/setup/src/install.rs`: `install`, `download_url` |

## Cargo workspace

`Cargo.toml` workspace members: `crates/core` (`rinkside-core`), `crates/builder`
(`nhl-legacy-builder`), `crates/launcher` (`rinkside`), `crates/setup`
(`rinkside-setup`). Version `0.9.0` (workspace),
Rust 1.92+, release profile `opt-level 3`, thin LTO, `codegen-units 1`, `strip`. Tauri 2.12, ureq 2
(gzip, json), sha2, dirs, open. `README.md` is the short human version.

### Building: `build.ps1`, `build-linux.sh`, `setup-linux.sh`

- `build.ps1 [-Linux [-Distro rinkside-jammy]]`: `cargo build --release --workspace`,
  then `cargo test --release --workspace -q`; Windows outputs in
  `target/release` (`rinkside.exe`, `rinkside-setup.exe`,
  `nhl-legacy-builder.exe`). With `-Linux` it rsyncs the folder into the WSL distro
  (default `rinkside-jammy`, Ubuntu 22.04) and runs `build-linux.sh`, copying results
  to `target/linux`.
- Both scripts set `CARGO_ENCODED_RUSTFLAGS=--remap-path-prefix=<Cargo home>=cargo`, so the
  programs carry `cargo/registry/...` in dependencies' panic locations instead of the build
  account's home folder. It replaces any `RUSTFLAGS` set in the environment.
- `build-linux.sh`: builds `nhl-legacy-builder`, runs the tests, then
  `cargo tauri build --bundles appimage` in `crates/launcher` and `crates/setup`.
  Outputs in `target/linux`: `rinkside` (launcher AppImage), `rinkside-setup`
  (setup AppImage), `nhl-legacy-builder`. AppImages carry WebKitGTK, GTK, libsoup;
  they need glibc 2.35+ from the system. Sets `APPIMAGE_EXTRACT_AND_RUN=1` and strips
  `/mnt/` entries from `PATH`.
- `setup-linux.sh`: one time, as your own user: installs the build packages (with sudo),
  Rust and `tauri-cli` on Ubuntu 22.04+ (native or the WSL distro).
- Releases: the game repository's `release/launcher.ref` pins the commit a release ships;
  its `scripts/fetch_launcher.ps1 -Build` runs `build.ps1`, and the `linux` job of its
  `.github/workflows/release.yml` runs `build-linux.sh` on Ubuntu 22.04.
- The launcher and setup draw with the system WebView2 on Windows. A plain `cargo
  build` on Linux needs `webkit2gtk-4.1` and `libsoup-3.0` dev packages.
- `.gitignore` ignores `target/`; each Tauri crate ignores its generated `gen/`.

### Crate `rinkside-core` (`crates/core`)

Shared logic for launcher, setup and installer. `lib.rs` exports:
`GAME_RUNS_HERE` (false on macOS: the launcher runs there for sign-in/profile/friends
but installs, game start and updates are off), `sha256_hex`, `hex`, `sha256_file`.

#### `config.rs`
- `DEFAULT_SERVER`: the community server URL the launcher and game connect to (the
  game also reaches the Blaze server and the tunnel at its host). `WEBSITE`: the
  public site that forwards to it. `shown_server`, `shown_host` display the website
  address for the default server; the launcher still connects to `DEFAULT_SERVER`
  itself because large downloads time out through the forwarder and Blaze/tunnel
  ports are not forwarded.
- `struct Config` fields (JSON keys in `launcher.json` match the field names):
  - `server`: server URL. `main_server`, `main_token`: while on staging, the main
    server and its session to return to ("" otherwise).
  - `token`: session ("" = signed out). `username`; `id_name`: the sign-up name the
    game's XUID, saves and clubs are built from; it stays when the username changes
    ("" = username).
  - `install_dir`: folder holding `nhllegacy.exe`. `last_iso`.
  - `offline`: "Play offline (no account)". `latest_art` (default true): keep the
    server's player photos, logos and 2026-27 jerseys installed; looks only.
    `classic_rosters` (default false): the game's own 2014-15 rosters, offline only.
    `auto_update` (default true): install the server's release on start.
  - `runner` ("auto" or a path to a Proton `proton` script / `wine`), `proton_dir`
    (extra folder of Protons), `theme` ("light"|"dark"|"system").
  - Unknown keys are kept in `extra` and written back unchanged.
- Legacy keys handled on load: a file without `latest_art` gets `true`;
  `jerseys_2627`, `latest_packs`, `auto_rosters` are dropped. A leading UTF-8 BOM is
  stripped. Invalid `theme` becomes "light"; empty `runner` becomes "auto".
- `save` writes pretty JSON via `write_private` (0600 on Unix) to `launcher.json.tmp`, then
  renames it over `launcher.json`, so an interrupted save keeps the old settings.
- `switch_to_staging(url, token)` / `switch_to_main()`: swap `server`/`token` with
  `main_server`/`main_token` (returns false when already on staging / not on staging).
  Unit-tested.
- Helpers: `wants_art` (`latest_art && !classic_rosters`), `art_options`
  (`["jerseys2627"]` or empty), `id_name`, `save_dir`, `game_path`, `installed`,
  `server_host`, `host_of`.

#### `paths.rs`
`config_dir` (creates it; `RINKSIDE_CONFIG_DIR` override), `data_dir`, `prefix_dir`,
`self_path` (the AppImage file when `APPIMAGE` is set, else the current exe),
`exe_dir`, `GAME_EXE = "nhllegacy.exe"`, `builder_name`, `launcher_name`,
`guest_path` (a Linux path as Wine sees it: `Z:` plus backslashes; unchanged on
Windows).

#### `launch.rs`
- `game_env(cfg)`: always sets `NHL_PROFILE_NAME` (username or "Player"),
  `NHL_MATCH_SERVER` (server URL), `DISABLE_CH_LAYER=1` (turns off a trainer's Vulkan
  layer; the code comment records GPU-reset crashes caused by it). Sets
  `NHL_PROFILE_ID` (`id_name`) when a username exists and `NHL_ACCOUNT_TOKEN` when a
  token exists. These are read by the game (`src/name_tags.h`, `src/account.h` as
  cited in the code).
- `start_game(cfg, env)`: errors on macOS or when no runner is found; builds the
  command from `runner::resolve(...).command(exe)`, adds `--user_data_root
  <guest_path(save_dir)>`, the env, `current_dir = install_dir`, null stdin, spawns.
- `outside_appimage(cmd)`: when running from an AppImage, removes AppImage-specific
  variables (`APPIMAGE_VARS`, `APPIMAGE_SET_VARS`) and strips AppImage folders from
  search-path variables (`APPIMAGE_PATH_VARS`) for the child. Without this Proton's
  Python looked inside the AppImage ("No module named 'encodings'").
- `hide_console` (Windows `CREATE_NO_WINDOW`), `start_detached`, `running`.

#### `runner.rs`
`enum Runner { Native, Proton{name, proton, steam_root}, Wine{wine} }`.
`label`, `setting` (value stored in `Config.runner`), `command(exe)` (Proton:
`proton run <exe>` with `STEAM_COMPAT_DATA_PATH=<prefix>` and
`STEAM_COMPAT_CLIENT_INSTALL_PATH`; Wine: `WINEPREFIX=<prefix>/pfx`,
`WINEDLLOVERRIDES=mscoree,mshtml=`). `detect_all(proton_dir)`: Windows returns
`[Native]`; Linux returns Protons (Steam roots `.steam/root`, `.steam/steam`,
`.local/share/Steam`, Debian and Flatpak installs; every library in
`libraryfolders.vdf`; `compatibilitytools.d`; `/usr/share/steam/compatibilitytools.d`;
`STEAM_EXTRA_COMPAT_TOOLS_PATHS`; the `proton_dir` setting) sorted newest first by
`proton_rank` (numbered releases, then Experimental, then other names), then `wine` on
`PATH`. `resolve(setting, proton_dir)`: "auto"/empty picks the best; a path picks that
Proton (folder or script) or wine program.

#### `updater.rs` (self-update)
See "Updates" below. Exports `channel`, `UpdateResult{version, changed, restart}`,
`LEGACY_LAUNCHER = "NHL Legacy Online.exe"`, `run_update`, `clean_old_files`,
`release_version`, `packaged_release`.

#### `packs.rs` (roster and picture packs)
See "Roster and picture packs" below.

#### `http.rs`
Blocking ureq client, one shared agent (connect timeout 5 s, read/write 60 s, user
agent `RinkSide/1`). `HttpResult{status, body, raw, error, token}` (status 0 = unreachable).
`request(method, base, path, Body, token)` adds `Authorization: Bearer <token>` (and, for the sign-in and game-ticket
paths in `hwid::wants_hwid`, the machine's hardware ID as `X-RinkSide-Hwid`, `crates/core/src/hwid.rs`, see
the game repository's `documentation/online/moderation.md`) and records
the token in the result (the launcher signs out on a 401 only if it is still the current one).
`get`, `get_to` (streams to a writer; error bodies not written), `retrying` (up to 3
tries, waits 1 s then 3 s, retries status 0 and 5xx only), `download_to(url, out,
progress, cancel)` (used by Setup; checks `Content-Length`), `url_path`
(percent-encoding). Call from worker threads only.

#### `game_settings.rs`
`GameSettings::load(install_dir)` reads `<install>/nhl_enhancements.ini` (`key=value`
lines), typed getters `int`/`bool`/`str`, setters, `save` rewrites the whole file and
keeps unknown keys. The in-game F1 menu writes the same file (format owner:
`renderer/core/nhl_settings.h`).

#### `audio_devices.rs`
`microphones()`: Windows lists capture endpoints via PowerShell `Get-PnpDevice`
(instance ids `SWD\MMDEVAPI\{0.0.1.*}`); Linux parses `pactl list sources`
descriptions, skipping "Monitor of" entries. Names feed the game's
`voice_input_device` key.

#### `mover.rs`
`target_for(from, chosen)` (the chosen folder if empty/new, else a subfolder named
like the current one), `move_install(from, to, done, total)`: refuses a target inside
the game folder (checked on the nearest existing ancestor, so a target several new levels
deep is caught too) or a non-empty target; tries `rename`; on failure copies every file
(counting bytes), deletes the old folder, and on copy failure removes the partial
copy. Returns the new folder plus a note if the old one could not be deleted.

### Crate `nhl-legacy-builder` (`crates/builder`)

The installer, no window. Same commands and output as the C++ packager (so either
launcher can run either one).

- `main.rs`: CLI `install --iso|--from <path> --out <dir>`, `verify --iso|--from`,
  options `--payload <dir>` (default `<exe dir>/payload`), `--runner <path>` (Linux:
  Proton/wine for the unpacker; default from `launcher.json`), `--help`, `--version`.
  With no arguments it prompts for the dump and install folder (default `NHL Legacy`)
  and waits for Enter. `--iso` and `--from` are mutually exclusive; one is required.
  Exit codes: 0 ok, 1 install error (`ERROR: <text>` on stderr), 2 usage.
- `install.rs`: `run(opts)`: load manifest; open source; hash `default.xex`; compare
  size and SHA-256 with the manifest (`HashMismatch`); `verify` stops here. Install:
  create `<out>/game`, write-probe `<out>/.write_probe`, check free space (`needed =
  bytes on disc + payload size + 256 MB slack`), write the `.nhl-legacy-install.incomplete`
  marker, then three stages:
  1. `[stage] 1/3 Copying the game from your disc`: `Source::extract_all` into `<out>/game`.
  2. `[stage] 2/3 Installing RinkSide`: copy every top-level payload file except
     `manifest.toml`, `*.md`, `README*` into `<out>`; fails if the `[port] exe` is
     missing.
  3. `[stage] 3/3 Unpacking the game's archives (a few minutes)`: optional.
     `find_unpacker` looks in `payload/extractor` for `fightnight.bms` plus
     `extract_big_cli` and `quickbms` (native builds if present, else the `.exe`
     builds run through the resolved runner). Runs `extract_big_cli --quickbms ... --script
     fightnight.bms --source <game> --target <game>/_compiled`. Progress weights archives by
     size and estimates the running one from the growth of the unpacked tree
     (`TreeSize`). Failure (no unpacker in the payload or nothing to run it, a spawn error,
     a non-zero exit) fails the install with `ExtractFailed`: the game would run from the
     `.big` files, but roster and picture packs are built from `game/_compiled`.
  The marker is removed on success (it stays after any failure).
- `source.rs`: `Source::{Iso(DiscImage), Folder{..}}`; `open`, `describe`,
  `hash_default_xex`, `list`, `extract_all` (4 MB chunks read from the file, not the
  mapping, so a read error is an error, not a crash; maps write failure to `DiskFull` or
  `ExtractFailed`). Every destination is built with `rinkside_core::join_rel` and checked
  before anything is written. Folder input needs `default.xex` at its root.
- `xdvdfs.rs`: `DiscImage` reads Xbox 360 XDVDFS/GDFX via memory mapping; entry names
  `join_rel` refuses (`..`, `C:x`, device names, trailing dot or space) make the image
  `Truncated`, as does a directory table listed twice; looks for the
  `MICROSOFT*XBOX*MEDIA` descriptor in sector 32 at partition offsets `0x0`, `0xFB20`,
  `0x20600`, `0x2080000`, `0xFD90000`, `0x18300000`; walks the directory trees with an
  explicit stack (depth cap 256, cycle detection). Mirrors the SDK's
  `DiscImageDevice`.
- `manifest.rs`: reads `payload/manifest.toml` (simple `key = value`): `[tool] version`,
  `[xex] title`, `sha256`, `size_bytes`, `[port] exe`. Requires `xex.sha256` (64 chars)
  and `port.exe`.
- `errors.rs`: `Code` enum (InputMissing, NotXdvdfs, Truncated, NoDefaultXex,
  HashMismatch, BadPayload, DiskFull, OutDirUnwritable, ExtractFailed) with player-facing text.
  The Rust builder has fewer codes than the C++ one (see below): the "what did you pick"
  diagnosis (`input_check.cpp`) is C++ only.
- `progress.rs`: output protocol the launcher parses. `[stage] n/3 text` lines start a
  step; `  12.3%  45.6 MB/s  <file>` redrawn with `\r` (throttled to 100 ms) is the step's
  progress.

### Crate `rinkside` launcher (`crates/launcher`)

Tauri 2 app. Window config `tauri.conf.json`: label `main`, 1200x740 (min 960x620),
frameless (`decorations: false`), starts hidden and shows itself after first draw (a
2.5 s fallback in `app::start`). CSP allows only `'self'` and Discord's CDN images.
`tauri.linux.conf.json`: transparent window, AppImage bundle, category Game.
`capabilities/default.json` limits window permissions to minimize, maximize,
close, show, focus, drag/resize. Windows 11 rounded corners via `DwmSetWindowAttribute`
in `main.rs`.

Architecture: Rust owns all state; the window only draws. `ui/app.js` calls the
Tauri command `call(action, args)` (returns the new `View`) and listens to the `state`
event; `snapshot` returns the first `View`. A thread in `app::start` calls `App::tick`
every 100 ms and emits `state` when the `View` changed (`PartialEq`). The tick re-reads
`rosterpack.json` only while a roster sync runs or after one, and rebuilds the friends and
online lists only when an answer or the username changed.

#### `src/main.rs`
`main`: handles `--apply-roster-pack <pack> <install folder>` (headless; exit 0/1).
If the launcher file is the legacy `NHL Legacy Online.exe` and `RinkSide.exe` exists,
starts it and exits (rename handover). Then one launcher per settings folder: it takes an
exclusive lock on `<config dir>/launcher.lock`, waits up to 10 s for it (a launcher its own
self-update started) and otherwise exits silently. On first run (no `launcher.json`) reads the
first line of `server.txt` beside the launcher as `cfg.server` (release builds written
by `package_online.ps1 -Server`; `publish_update.ps1` never uploads it). Starts a thread
that calls `clean_old_files` 10 times at 1 s intervals. Then `start_update` (if
`auto_update`), `start_art_sync`, `sync_rosters_now`, and the Tauri builder.

#### `src/app.rs` (`App`)
`App::new` picks the start page (`Play` when installed or game unsupported, else
`Install`), `NHLLAUNCHER_TAB=<page>` overrides it. Window pages in `ui/index.html`:
Play, Lobbies, Profile, Install, Account, Settings. Each long-running task is a
`Job<T>` (`jobs.rs`: one thread per slot, result taken once by the next tick).

Actions handled in `App::call` (names sent by `app.js`):
`navigate`, `set_friends_open`, `set_theme`, `log_in`, `create_account`
(`POST /api/login`, `/api/register`), `choose_iso`, `choose_install_folder`,
`browse_runner`, `browse_proton_dir`, `proton_dir_edited`, `iso_edited`,
`install_to_edited`, `install`, `move_install`, `use_folder` (adopt an existing
install folder containing `nhllegacy.exe`), `get_rosters`, `set_classic_rosters`,
`gmc_roster_use` / `gmc_roster_browse` / `gmc_roster_remove` / `gmc_roster_refresh` (GM Connected custom
roster, `gmc_roster.rs`: the game's roster saves found under the save folder's
`<profile>/454109EC/Headers/00000001/*.header` named `ROSTER1...`, sent to `/api/gmc/roster`; the Rosters
card's "GM Connected league roster" picker, shown when signed in on the 2026-27 rosters),
`gmc_league_delete` (`gmc_leagues.rs`: the card's "Your GM Connected leagues" list from `/api/gmc/leagues`,
asked once per sign-in and on opening Install; Delete asks for a second click, then `DELETE /api/gmc/leagues/<id>`),
`set_latest_art`, `play_online`, `play_offline`, `report_problem`, `refresh_profile`,
`open_leaderboard`, `accept_friend`, `remove_friend`, `add_friend`, `refresh_friends`,
`set_graphic`, `set_voice_input`, `set_voice_enabled`, `set_runner`, `check_updates`,
`set_auto_update`, `discord_login`, `discord_link`, `discord_reset`, `discord_cancel`,
`discord_unlink`, `sign_out`, `set_staging`, `change_username`, `change_password`.
Unknown actions are logged.

Server endpoints the launcher calls (base is `cfg.server`; Bearer token when signed in):
`POST /api/login`, `/api/register`, `/api/logout`, `/api/password`,
`/api/account/username`, `/api/discord/start`, `/api/discord/poll`, `/api/discord/unlink`,
`GET /api/me`, `/api/staging`, `/api/players/<name>`, `/api/friends`, `POST /api/friends`,
`DELETE /api/friends/<name>`, `GET /api/online`, `/api/lobbies`,
`POST /api/game-ticket`, `/api/reports`, `/api/auth/main` (on the staging server), plus
`/updates/...` and `/rosters/latest.*` below. Server side: the game repository's `documentation/servers/matchserver.md`.

Behaviours by feature:
- Install: `start_install` runs `installer::start` (builder next to the launcher,
  `install --iso --out`, plus `--runner` on Linux). `finish_install` accepts success only
  when exit code is 0 and `<dir>/nhllegacy.exe` exists; then stores `install_dir`/`last_iso`,
  goes to Play, and syncs rosters and pictures. Failure text is the builder's `ERROR:` line.
  Overall install bar weights stages 35% / 5% / 60% (`STAGE_SHARE` in `installer.rs`).
- Updates, installs, moves and game starts exclude each other: `start_update` refuses while
  an install, a move or a game start runs; `start_install` (with a toast), `start_move` and
  Play refuse while an update runs (`busy_with_game_files` includes the update, and the Play
  buttons show busy via `launch_busy`). So a self-update restart never cuts one off.
  `use_folder` starts an update (when `auto_update`) to bring that install's game program
  in line. "Update now" (`get_rosters`) refuses during a game start or a move.
- Play (`start_game(online)`): refuses while launch/art/roster/move/update jobs or the game run;
  `classic_rosters` starts the game offline directly without syncs. Online without a
  token navigates to Account. Online env adds `NHL_ONLINE=1`, `NHL_ONLINE_SERVER=<host>`,
  `NHL_ONLINE_TUNNEL=<host>:47801`, `NHL_RINKSIDE_VERSION`, `NHL_RINKSIDE_PLATFORM`
  (`windows`/`linux`). Prep thread: `sync_art_packs`, `sync_roster_pack`, then (with a
  token) `POST /api/game-ticket {version, platform}`. HTTP 401 = signed out; 426 = a newer
  release exists: shows the server's message and starts an update instead of the game; 403 =
  the account or computer is banned (or the server needs `--require-hwid`): `LaunchPrep.refused`,
  shown for 30 s (`notice`, also used for a 403 sign-in) and the game is not started. The
  ticket goes to the game as `NHL_ONLINE_TICKET`. A failed sync does not block starting.
- Crash reports: `upload_crash_reports` sends the oldest unsent `<install>/logs/crash_*.txt`
  (plus up to 2 MB of the session log created before the crash) to `POST /api/reports`
  as `text/plain`, then renames the file to `.sent`. `report_problem` sends, installed or
  not (signed in only): a header (`log none` when there is no game log), the launcher
  version and Windows build, the runtime DLL list (`launcher_log::runtime_dlls`: every copy
  of the VC++ runtime, `vulkan-1.dll` and common mod DLLs the loader could pick, game
  folder, System32, then PATH, with file versions, plus the game folder's DLLs), the last
  256 KB of `launcher.log`, then the newest game `.log` (up to 3 MB). Only the end of a log
  is read (`read_tail`).
- VC++ runtime: every Play first runs `updater::ensure_vc_runtime` in the prep job (the
  classic-rosters start too). When System32 has all four DLLs at `VC_RUNTIME_MIN` (14.44,
  the game's MSVC toolset) or newer, or the game folder already has them, nothing is
  fetched; otherwise the release's copies (the manifest's `vc_runtime`) are downloaded into
  the game folder. A failure is logged and the game starts anyway. Updates never download
  them: they are not in `files` or `install`, so launchers from before this (which download
  every `files` entry) don't get them either. `RINKSIDE_SYSTEM32` replaces the System32
  folder looked in (tests). E2E: `scripts/launcher_vc_runtime_test.mjs`.
- Game exit: `note_game_exit` logs the exit code. A loader failure (`0xC0000142`,
  `0xC0000135`, `0xC000007B`, `0xC0000139`: the game never ran, so no game log or crash
  report) also logs the DLL list and shows a notice pointing at Report a problem.
  On Windows, `0xC0000142` and `0xC0000135` also trigger exactly one diagnostic retry
  (`launch_diagnosis.rs`): the same executable, arguments, directory and environment under
  `CreateProcessW`'s `DEBUG_ONLY_THIS_PROCESS`. Windows tells a debugger nothing about a failed
  `DLL_PROCESS_ATTACH`, so each loaded DLL's entry point gets a one-shot `int3`: the loader runs
  entry points one at a time, and the last one reached ("DLL init: ...") before the exit is the
  DLL that failed. `launcher.log` gets a block with the DLL loads/unloads in order (path, version,
  size), the DLL inits, debug strings, exceptions with their module, the exit code and
  `failing DLL: <path> (version, size)`; the notice names it. (The last DLL *loaded* is logged too,
  but only as a clue: a failing DLL's own dependencies load after it.) Other exceptions go to the
  game. After 15 s a retry that runs restores every entry point not reached yet and detaches,
  and the game keeps running ("the second start worked"). Report a problem includes the block
  (a report asked for during the diagnosis waits for it). E2E: `scripts/launcher_report_test.mjs`
  (a DLL whose DllMain returns FALSE, printing nothing; a second start that works). Its three
  "window failure" checks fail on Windows 11 26200 with this WebView2 runtime on master too: a
  missing `WEBVIEW2_BROWSER_EXECUTABLE_FOLDER` no longer fails the window (2026-11-29).
- Window failure (`main.rs` `window_failed`, e.g. no WebView2 runtime): logs it, sends a
  report with `launcher.log` right away when there is a session token, and shows a Windows
  message box with the log path. E2E: `scripts/launcher_report_test.mjs` (a real
  `0xC0000142` from `scripts/launcher_report_e2e`, and a bogus
  `WEBVIEW2_BROWSER_EXECUTABLE_FOLDER`).
- Settings lists the microphones (a PowerShell run on Windows) once per visit to the page.
- Rosters/pictures: `sync_rosters_now`, `start_art_sync`, `apply_pack_choices` (defers
  while the game runs or downloads write; `classic_rosters` removes both pack types).
- Settings: `set_graphic(key, index)` writes `nhl_enhancements.ini` keys: `fps_cap`
  (caps `[0, 60, 120, 144, 165, 240, -1]`: 0 game's own 30/60, -1 uncapped),
  `display_mode` (0/1/2) and `fullscreen`, `window_width`/`window_height`
  (1280x720 ... 3840x2160), `render` (720p/1080p/1440p: `render_1080p` + `supersampling`), `ffx_effect`
  (`bilinear`/`fsr`/`cas`), `anisotropic`, `fxaa`; voice: `voice`, `voice_input_device`.
  Controller: `pad_ls_sens`/`pad_rs_sens` (x100), `pad_ls_antidz`/`pad_rs_antidz`,
  `pad_ls_outer`/`pad_rs_outer`, `pad_ls_curve`/`pad_rs_curve`, `pad_remap`,
  `pad_rumble`, `pad_mute_p2` (meanings: src/pad_tuning.h). Settings > Controller >
  Advanced controller settings (Open expands the panel in place) saves each change at once
  through `set_controller {values: {key: value, ...}}` (a preset is one save; out-of-range
  values are skipped) and answers with the refreshed view. The view carries `pad_values`
  (every integer key, defaults when unset), `pad_remap`, `pad_mute_p2`. Sliders save on
  release. E2E: `node scripts/launcher_controller_test.mjs <rinkside.exe> <run dir>`
  (WebView2 over DevTools, throwaway install, screenshots in both themes; also wheels a
  remap dropdown to its last option with real mouse input). Launcher dropdowns close when the
  page scrolls but not when their own list scrolls (app.js `Select`; `.menu` has
  `overscroll-behavior: contain`).
  Re-read every 2 s because the F1 menu edits the same file. Takes effect on next game start.
- Linux runner settings: `runner`, `proton_dir`, `set_runner`, `runner_note`.
- Friends: polled every 15 s while the list is open, 60 s otherwise (`poll_friends`);
  `/api/lobbies` every 15 s on Play (8 s on Lobbies); profile loaded on Profile/Play.
- Discord: `discord_flow` posts `/api/discord/start {mode: login|link|reset}`, opens the
  returned `https://discord.com/...` URL (anything else is rejected), polls
  `/api/discord/poll` every 1.5 s for up to 10 minutes. Status 499 = cancelled.
- Staging (dev accounts): `/api/staging` reveals the staging URL; `set_staging` signs in
  to staging via `/api/auth/main` with the main session, `Config::switch_to_staging`; going
  back calls `switch_to_main` and updates (the staging build is replaced by the public one).
- Env var `NHLLAUNCHER_DEMO=1` (also `signedout`, `unlinked`, `discordwait` modes in
  `app.rs::demo`) fills every page with sample data; `NHLLAUNCHER_PREVIEW_MAC=1` shows the Mac
  pages anywhere. The UI also renders in a browser given `window.RS_PREVIEW`.

#### `src/installer.rs`, `jobs.rs`, `profile.rs`, `view.rs`
As in the table above. `profile.rs` ranks: rating >=1500 Hall of Fame, >=1300 All-Star,
>=1100 Starter, >=900 Prospect, else Rookie ("match server's thresholds"); rank
"Unranked" means still in placement games.

#### `ui/`
`index.html` (pages as `<section class="page" data-page=...>`), `app.js` (one IIFE; drawing
code only, "decides nothing the Rust side should"), `styles.css`, `theme-boot.js` (applies
the stored theme from `localStorage` key `rs-theme` before first paint and adds a `linux`
class), `assets/` (`logo.svg`, `logo.png`, `wordmark.png`, one PNG per rank badge:
`rookie`, `prospect`, `starter`, `all-star`, `hall-of-fame`), `assets/fonts/Archivo.ttf` (SIL OFL).

### Crate `rinkside-setup` (`crates/setup`)

Tauri 2 app, 640x560 fixed window, same look. `main.rs`: `View{screen: form|working|installed,
folder, desktop_shortcut, menu_shortcut, menu_label, installed_at, status, progress (0..1), error, theme}`; actions `folder`,
`desktop`, `menu`, `browse`, `install`, `cancel`, `show_form`, `open_installed`.
`RINKSIDE_SETUP_SCREEN=form|working|installed|error` shows a sample screen. If a launcher is
already recorded, shows "installed" with an Open button. On success it starts the launcher
(`launch::start_detached`) and quits. Window files in `crates/setup/ui/`: `index.html`,
`setup.js` (draws the `state` event, sends `call(action, args)`), `setup.css`, `boot.js`
(pre-paint, adds the `linux` class).

`install.rs`:
- `download_url()`: `<server>/updates/download/RinkSide.zip` (Windows) or
  `RinkSide-linux.tar.gz`; server is `option_env!("RINKSIDE_SERVER")` at build time or
  `DEFAULT_SERVER`.
- `default_folder`, `folder_for_pick` (adds a `RinkSide` subfolder unless the picked folder
  already is one or holds the launcher).
- `install`: refuses macOS; write-tests the folder; downloads into a private temp dir
  (`tempfile`, prefix `RinkSide-Setup-`) with progress to 900/1000; unpacks (zip on Windows,
  tar.gz with permissions on Linux) at 920; finds the folder containing the launcher
  (the archive holds one `RinkSide-<version>` folder) and copies it over the install folder;
  records `setup.json`; adds shortcuts (Windows `.lnk` via `mslnk` on Desktop and Start menu
  Programs; Linux `rinkside.desktop` in applications and Desktop, icon `rinkside.png` beside
  the launcher).

## Build scripts: `crates/{launcher,setup}/build.rs`

Both files are identical and contain only `fn main() { tauri_build::build(); }`. They are the Cargo build scripts of the `launcher` and `setup` Tauri crates; `tauri-build` is a `[build-dependencies]` entry in each crate's `Cargo.toml` (workspace-inherited). `tauri_build::build()` is the standard Tauri step that processes `tauri.conf.json` (and the platform override `tauri.linux.conf.json`), the `capabilities/` folder and the `icons/` folder at compile time, so the crate's `tauri::generate_context!` call works. No custom logic, env vars or flags live in either file. Edit them only if a crate needs non-default Tauri build attributes (inferred).

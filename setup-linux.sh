#!/usr/bin/env bash
# One time: makes an Ubuntu 22.04 (or newer) system ready to build the Linux
# programs with build-linux.sh. Installs the build packages (with sudo), then
# Rust and the Tauri CLI for the account that runs it.
#   On Linux:  bash setup-linux.sh        (as your own user, not with sudo)
#   In WSL:    wsl --install -d Ubuntu-22.04 --name rinkside-jammy
#              wsl -d rinkside-jammy -u root --exec bash setup-linux.sh
set -euo pipefail
SUDO=""
if [ "$(id -u)" -ne 0 ]; then SUDO="sudo"; fi
# Ubuntu 24.04 renamed libfuse2 to libfuse2t64.
FUSE=libfuse2
if apt-cache show libfuse2t64 >/dev/null 2>&1; then FUSE=libfuse2t64; fi
$SUDO apt-get update -qq
$SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
  ca-certificates curl rsync file pkg-config build-essential "$FUSE" \
  libwebkit2gtk-4.1-dev libsoup-3.0-dev libgtk-3-dev libayatana-appindicator3-dev librsvg2-dev libssl-dev libxdo-dev
if ! command -v cargo >/dev/null && [ ! -x "$HOME/.cargo/bin/cargo" ]; then
  curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain stable
fi
if [ -f "$HOME/.cargo/env" ]; then . "$HOME/.cargo/env"; fi
cargo install tauri-cli --version "^2" --locked
rustc --version
cargo tauri --version

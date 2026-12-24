#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/quickshell"

echo "==> Checking Arch Linux build & runtime dependencies..."
for cmd in cargo rustc quickshell; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Missing required tool: $cmd"
        echo "Install on Arch with: sudo pacman -S rust && paru -S quickshell-git"
        exit 1
    fi
done

echo "==> Checking optional runtime utilities..."
OPTIONAL=(wpctl pactl brightnessctl playerctl nmcli bluetoothctl powerprofilesctl wl-copy awww)
MISSING_OPT=()
for cmd in "${OPTIONAL[@]}"; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        MISSING_OPT+=("$cmd")
    fi
done
if [ "${#MISSING_OPT[@]}" -gt 0 ]; then
    echo "Optional utilities not found in PATH: ${MISSING_OPT[*]}"
    echo "Suggested Arch packages:"
    echo "  sudo pacman -S wireplumber pipewire-pulse brightnessctl playerctl networkmanager bluez-utils power-profiles-daemon wl-clipboard"
fi

echo "==> Building qs-shell-daemon (Rust release, LTO + stripped)..."
cargo build --release --manifest-path "$SCRIPT_DIR/backend/Cargo.toml"

mkdir -p "$SCRIPT_DIR/bin"
cp -f "$SCRIPT_DIR/backend/target/release/qs-shell-daemon" "$SCRIPT_DIR/bin/qs-shell-daemon"
chmod +x "$SCRIPT_DIR/bin/qs-shell-daemon"

echo "==> Built binary size:"
ls -lh "$SCRIPT_DIR/bin/qs-shell-daemon"

if [ "${1:-}" = "--install" ]; then
    echo "==> Installing to $TARGET_DIR..."
    mkdir -p "$TARGET_DIR/bin"
    cp -f "$SCRIPT_DIR"/*.qml "$TARGET_DIR/"
    cp -f "$SCRIPT_DIR/bin/qs-shell-daemon" "$TARGET_DIR/bin/qs-shell-daemon"
    chmod +x "$TARGET_DIR/bin/qs-shell-daemon"
    echo "==> Installed! Reload with: pkill quickshell; quickshell &"
else
    echo "==> Build complete! Run './install.sh --install' to deploy to $TARGET_DIR,"
    echo "    or test directly with: quickshell -p \"$SCRIPT_DIR/shell.qml\""
fi

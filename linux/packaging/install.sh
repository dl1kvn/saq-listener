#!/usr/bin/env bash
# Adds SAQ Listener to the application menu of the current user (no root
# needed). The program stays in this folder; run uninstall.sh to remove the
# menu entry again.
set -euo pipefail
dir="$(cd "$(dirname "$0")" && pwd)"
apps="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
icons="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/192x192/apps"
mkdir -p "$apps" "$icons"
cp "$dir/data/app_icon.png" "$icons/de.dl1kvn.saqlistener.png"
cat > "$apps/de.dl1kvn.saqlistener.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=SAQ Listener
Comment=Sound-card VLF receiver (5–24 kHz)
Comment[de]=VLF-Empfänger über die Soundkarte (5–24 kHz)
Exec="$dir/saq_listener"
Icon=de.dl1kvn.saqlistener
Categories=AudioVideo;Audio;HamRadio;
StartupWMClass=de.dl1kvn.saqlistener
Terminal=false
EOF
command -v update-desktop-database >/dev/null && update-desktop-database "$apps" || true
echo "SAQ Listener added to the application menu."

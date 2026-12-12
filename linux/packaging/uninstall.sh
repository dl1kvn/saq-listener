#!/usr/bin/env bash
# Removes the menu entry made by install.sh. Settings stay in
# ~/.config/saq-listener; delete this folder to remove the program itself.
set -euo pipefail
data="${XDG_DATA_HOME:-$HOME/.local/share}"
rm -f "$data/applications/de.dl1kvn.saqlistener.desktop" \
      "$data/icons/hicolor/192x192/apps/de.dl1kvn.saqlistener.png"
command -v update-desktop-database >/dev/null && update-desktop-database "$data/applications" || true
echo "SAQ Listener removed from the application menu."

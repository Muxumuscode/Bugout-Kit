#!/bin/sh
# Remove Bugout Kit: the app, the AI, books and maps it downloaded. Your documents and saved information stay unless you add --all. Your vault always stays.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
data=${XDG_DATA_HOME:-$HOME/.local/share}
if [ ! -f "$here/Mux/bugout-kit.py" ] || [ ! -d "$here/Mux/data" ]; then echo "Run the uninstall.sh that is in the installed folder ($data/bugout-kit)."; exit 1; fi
python3 "$here/Mux/bugout-kit.py" --stop >/dev/null 2>&1 || true
rm -f "$HOME/.local/bin/bugout-kit" "$data/applications/bugout-kit.desktop" "$data/icons/hicolor/scalable/apps/bugout-kit.svg"
keep="$here/Documents and $here/Mux/data/store"
if [ "${1:-}" = --all ]; then rm -rf "$here/Documents" "$here/Mux/data"; keep=nothing; fi
if [ -d "$here/Vault" ]; then keep="$keep, and your vault in $here/Vault"; fi
# Only the folders this app made; anything else in here is yours.
rm -rf "$here/AI" "$here/Maps" "$here/Knowledge" "$here/Tools" "$here/Mux/web" "$here/Mux/template" "$here/Mux/linux" "$here/Mux/__pycache__" "$here/Mux/data/dl" "${XDG_CACHE_HOME:-$HOME/.cache}/bugout-kit"
rm -f "$here"/Mux/*.py "$here"/Mux/*.svg "$here"/Mux/*.ps1 "$here"/Mux/mux.config.json "$here"/Mux/data/address "$here"/Mux/data/*.json "$here"/Mux/data/*.log "$here"/Mux/data/lock "$here"/Mux/data/servers.pid "$here/READ ME.txt" "$here/install.sh" "$here/uninstall.sh"
rmdir "$here/Mux/data" "$here/Mux" "$here" 2>/dev/null || true
echo "Bugout Kit was removed. Kept: $keep"

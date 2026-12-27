#!/bin/sh
# Install Bugout Kit for this user and open it. No administrator rights, nothing outside your home folder.
# The same file is on a Bugout drive as "Install on this PC (Linux).sh": there it needs no internet.
#   sh install.sh             install or update, then open
#   sh install.sh --no-open   install or update only
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
data=${XDG_DATA_HOME:-$HOME/.local/share}
root=${BUGOUT_ROOT:-$data/bugout-kit}

if [ "$(id -u)" = 0 ] && [ -z "${BUGOUT_ROOT:-}" ]; then echo "Run this without sudo: Bugout Kit installs only for you. / Sin sudo: se instala solo para usted."; exit 1; fi
if ! command -v python3 >/dev/null 2>&1 || ! python3 -c 'import sys; sys.exit(sys.version_info < (3, 8))'; then
  echo "Bugout Kit needs Python 3.8 or newer. Install the package \"python3\" and run this again."
  echo "Bugout Kit necesita Python 3.8 o más nuevo. Instale el paquete \"python3\" y ejecute esto otra vez."; exit 1
fi
if [ "$(uname -m)" != x86_64 ]; then echo "Note: the AI and library are for 64-bit Intel and AMD computers. On this one ($(uname -m)) only the emergency cards and maps will work."; fi

mkdir -p "$root" "$data/applications" "$data/icons/hicolor/scalable/apps" "$HOME/.local/bin"
if [ "$here" != "$root" ]; then
  [ ! -f "$root/Mux/bugout-kit.py" ] || python3 "$root/Mux/bugout-kit.py" --stop >/dev/null 2>&1 || true
  # The app only. Your AI, books, maps, documents and saved information in the same folder are not touched.
  python3 -B "$here/Mux/bugout-kit.py" --copy-app "$here" "$root"
fi
mkdir -p "$root/Documents" "$root/Knowledge" "$root/AI/models" "$root/Maps"

cat > "$HOME/.local/bin/bugout-kit" <<EOF
#!/bin/sh
exec python3 "$root/Mux/bugout-kit.py" "\$@"
EOF
chmod 755 "$HOME/.local/bin/bugout-kit"
cp "$root/Mux/bugout-kit.svg" "$data/icons/hicolor/scalable/apps/bugout-kit.svg"
cat > "$data/applications/bugout-kit.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Bugout Kit
Comment=Emergency cards, offline AI and library
Comment[es]=Tarjetas de emergencia, IA y biblioteca sin internet
Exec=python3 "$root/Mux/bugout-kit.py"
Icon=$data/icons/hicolor/scalable/apps/bugout-kit.svg
Terminal=false
Categories=Utility;Education;
Keywords=emergency;first aid;survival;offline;emergencia;primeros auxilios;
Actions=quit;

[Desktop Action quit]
Name=Turn off Bugout Kit
Name[es]=Apagar Bugout Kit
Exec=python3 "$root/Mux/bugout-kit.py" --stop
EOF
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$data/applications" >/dev/null 2>&1 || true

echo "Bugout Kit is installed in $root"
echo "Open it from your apps menu, or type: bugout-kit"
echo "Ábralo desde su menú de aplicaciones, o escriba: bugout-kit"
[ "${1:-}" = --no-open ] || exec python3 "$root/Mux/bugout-kit.py"

#!/bin/sh
# Bugout Kit on Linux, run from this drive: nothing is installed. Open a terminal in this folder and type:
#   sh "Bugout Kit (Linux).sh"          open it
#   sh "Bugout Kit (Linux).sh" --stop   turn it off (do this before you unplug the drive)
# Bugout Kit en Linux, desde este disco, sin instalar nada. Abra una terminal en esta carpeta y escriba lo mismo.
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
if ! command -v python3 >/dev/null 2>&1 || ! python3 -c 'import sys; sys.exit(sys.version_info < (3, 8))'; then
  echo "Bugout Kit needs Python 3.8 or newer. Install the package \"python3\" and run this again."
  echo "Bugout Kit necesita Python 3.8 o más nuevo. Instale el paquete \"python3\" y ejecute esto otra vez."; exit 1
fi
[ "$#" -gt 0 ] || echo "Opening Bugout Kit from this drive. The first time takes a little longer. / Abriendo Bugout Kit desde este disco."
BUGOUT_FROM_DRIVE=1 exec python3 -B "$here/Mux/bugout-kit.py" "$@"

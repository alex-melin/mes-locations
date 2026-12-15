#!/bin/bash
# Solution de secours : compile l'app sur ce Mac et l'installe dans Applications.
# (La méthode normale est d'installer le fichier .dmg publié sur GitHub.)
set -e
cd "$(dirname "$0")"
if ! xcrun --find swiftc >/dev/null 2>&1; then
    echo "Les outils de développement Apple ne sont pas installés : une fenêtre va s'ouvrir, cliquez sur « Installer »,"
    echo "puis relancez Compiler.command."
    xcode-select --install || true
    read -p "Appuyez sur Entrée pour fermer..."
    exit 1
fi
bash scripts/build-app.sh
DEST="/Applications/Mes Locations.app"
pkill -x MesLocations 2>/dev/null || true
rm -rf "$DEST"
cp -R "build/Mes Locations.app" "$DEST"
echo "✅ « Mes Locations » est installée dans Applications."
open "$DEST"

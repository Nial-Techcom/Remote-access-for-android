#!/usr/bin/env bash
# Construit le .deb du Controller à partir du bundle Flutter Linux. Usage : tool/package-deb.sh <version> <sortie.deb>
set -euo pipefail
cd "$(dirname "$0")/.."
ver="${1:?version}"; out="$(realpath -m "${2:?sortie}")"
ver="${ver#v}"
b=build/linux/x64/release/bundle
[ -x "$b/nial_controller" ] || { echo "bundle introuvable : $b" >&2; exit 1; }
mkdir -p "$(dirname "$out")"
root="$(mktemp -d)"
install -d "$root/opt/nial-controller" "$root/usr/bin" "$root/usr/share/applications" "$root/DEBIAN"
cp -r "$b"/. "$root/opt/nial-controller/"
ln -s /opt/nial-controller/nial_controller "$root/usr/bin/nial-controller"
cat > "$root/usr/share/applications/nial-controller.desktop" <<D
[Desktop Entry]
Type=Application
Name=NIAL Controller
Comment=Contrôler vos téléphones NIAL
Exec=/opt/nial-controller/nial_controller
Terminal=false
Categories=Network;AudioVideo;
D
cat > "$root/DEBIAN/control" <<D
Package: nial-controller
Version: $ver
Section: net
Priority: optional
Architecture: amd64
Depends: libgtk-3-0, libsecret-1-0, libjsoncpp25 | libjsoncpp26 | libjsoncpp24
Maintainer: NIAL Techcom <noreply@nial.invalid>
Description: NIAL Controller (bureau Linux)
 Application pour piloter vos téléphones via votre serveur NIAL CONTROL.
D
find "$root" -type d -exec chmod 755 {} +
dpkg-deb --root-owner-group --build "$root" "$out"
dpkg-deb --info "$out" | head -12

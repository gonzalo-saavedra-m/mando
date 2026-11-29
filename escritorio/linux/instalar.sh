#!/bin/sh
# Instala Mando para el usuario actual. Se puede correr las veces que sea.
set -e
cd "$(dirname "$0")"
[ -x build/mando ] || ./build.sh

# Permiso sobre /dev/uinput para el usuario con sesión activa (uaccess), sin grupos ni root.
rule='KERNEL=="uinput", SUBSYSTEM=="misc", TAG+="uaccess", OPTIONS+="static_node=uinput"'
rules=/etc/udev/rules.d/60-mando.rules
if [ "$(cat "$rules" 2>/dev/null)" != "$rule" ]; then
    echo "$rule" | sudo tee "$rules" >/dev/null
    sudo udevadm control --reload
    sudo udevadm trigger --name-match=uinput
fi

bin="$HOME/.local/bin/mando"
icons="$HOME/.local/share/icons/hicolor"
mkdir -p "$HOME/.local/bin" "$HOME/.local/share/applications" "$HOME/.config/autostart" "$icons/256x256/apps"
cp mando.png "$icons/256x256/apps/local.mando.Mando.png"
gtk-update-icon-cache -q -t "$icons" 2>/dev/null || true # sin caché GNOME igual lo encuentra, solo más lento
# Copia y rename: no falla aunque la versión anterior esté corriendo.
cp build/mando "$bin.new" && mv "$bin.new" "$bin"

desktop() {
    cat <<DESKTOP
[Desktop Entry]
Type=Application
Name=Mando
Comment=Control remoto del computador desde el teléfono
Exec=$bin${1:+ $1}
Icon=local.mando.Mando
Terminal=false
DESKTOP
}
# El nombre del .desktop es el id de la app: así GNOME asocia la ventana con su ícono.
desktop "" > "$HOME/.local/share/applications/local.mando.Mando.desktop"
desktop --background > "$HOME/.config/autostart/local.mando.Mando.desktop"

# Reinicia la app para que tome el binario nuevo y el permiso de uinput.
pkill -x mando && sleep 1 || true # espera que suelte el nombre en el bus de sesión
setsid "$bin" >/dev/null 2>&1 < /dev/null &
echo "listo: Mando queda abierto y arranca solo al iniciar sesión"

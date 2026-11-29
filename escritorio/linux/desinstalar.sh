#!/bin/sh
# Deshace instalar.sh. Deja ~/.config/mando (los teléfonos vinculados) por si vuelves a instalar.
set -e
pkill -x mando || true

bin="$HOME/.local/bin/mando"
icons="$HOME/.local/share/icons/hicolor"
rm -f "$bin" "$bin.new" "$icons/256x256/apps/local.mando.Mando.png" \
    "$HOME/.local/share/applications/local.mando.Mando.desktop" "$HOME/.config/autostart/local.mando.Mando.desktop"
gtk-update-icon-cache -q -t "$icons" 2>/dev/null || true

rules=/etc/udev/rules.d/60-mando.rules
if [ -e "$rules" ]; then
    sudo rm -f "$rules"
    sudo udevadm control --reload
    sudo udevadm trigger --name-match=uinput
fi
echo "listo: Mando desinstalado. Los teléfonos vinculados siguen en ~/.config/mando; bórralo si no vas a volver a instalarlo"

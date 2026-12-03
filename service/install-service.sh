#!/bin/sh
# Easy Anti-Cheat service on Void Linux (runit), imitating the bits of systemd it needs.
# Run as root:  sudo sh service/install-service.sh [uid]     (uid of the player, default 1000)
set -eu
DIR=$(dirname "$(readlink -f "$0")")
PLAYER_UID=${1:-1000}
LIBEXEC=/usr/local/lib/eac-compat
SETUP_URL=https://modules-cdn.eac-prod.on.epicgames.com/service/linux_x64/easyanticheat_eos_setup

[ "$(id -u)" = 0 ] || { echo "Run as root (sudo)." >&2; exit 1; }
command -v gcc >/dev/null || { echo "Missing: gcc (xbps-install gcc)" >&2; exit 1; }

echo "1) Minimal libsystemd.so.0 (sd_listen_fds, sd_is_socket_unix, sd_notify) in /usr/local/lib"
gcc -O2 -shared -fPIC -Wl,-soname,libsystemd.so.0 -Wl,--version-script="$DIR/libsystemd.map" \
  -o /usr/local/lib/libsystemd.so.0 "$DIR/libsystemd-shim.c"
ldconfig

echo "2) Socket activator for @easyanticheat_eos in $LIBEXEC"
mkdir -p $LIBEXEC
gcc -O2 -o $LIBEXEC/eac-socket-activate "$DIR/eac-socket-activate.c"

echo "3) Fake systemctl (answers only the EAC installer) in /usr/local/bin"
install -m 755 "$DIR/systemctl" /usr/local/bin/systemctl

echo "4) runit service /etc/sv/easyanticheat_eos"
mkdir -p /etc/sv/easyanticheat_eos
install -m 755 "$DIR/runit-run" /etc/sv/easyanticheat_eos/run

echo "5) Official Easy Anti-Cheat installer from Epic (standalone, for every game)"
mkdir -p $LIBEXEC
curl -fsSL -o $LIBEXEC/easyanticheat_eos_setup "$SETUP_URL"
chmod +x $LIBEXEC/easyanticheat_eos_setup
PATH=/usr/local/bin:$PATH $LIBEXEC/easyanticheat_eos_setup install standalone --uid="$PLAYER_UID"

echo "6) Check"
sleep 6
sv status easyanticheat_eos || true
su -s /bin/sh "$(id -nu "$PLAYER_UID")" -c "$LIBEXEC/easyanticheat_eos_setup verify-installation standalone"

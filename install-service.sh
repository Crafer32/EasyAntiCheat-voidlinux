#!/bin/sh
# Easy Anti-Cheat service on Void (runit), using the shims in shim/. Run as root.
#   sudo sh install-service.sh [uid]     # uid of the player (default 1000)
#   sudo sh install-service.sh --remove
set -eu
DIR=$(dirname "$(readlink -f "$0")")/shim
LIBEXEC=/usr/local/lib/eac-compat
SETUP=$LIBEXEC/easyanticheat_eos_setup
[ "$(id -u)" = 0 ] || { echo "Run as root." >&2; exit 1; }

if [ "${1:-}" = --remove ]; then
  [ -x $SETUP ] && PATH=/usr/local/bin:$PATH $SETUP uninstall standalone || true
  rm -f /var/service/easyanticheat_eos; sleep 6
  rm -rf /etc/sv/easyanticheat_eos $LIBEXEC
  rm -f /usr/local/bin/systemctl /usr/local/lib/libsystemd.so.0; ldconfig
  echo "Removed."; exit 0
fi

echo "1) libsystemd.so.0: elogind's libelogind.so.0 (a full libsystemd) renamed"
# A partial libsystemd breaks other programs (Steam's libdbus), so use elogind's complete one.
# Only the SONAME changes: both names are 15 characters, so the binary layout stays the same.
LIBELOGIND=$(ldconfig -p | awk '$1 == "libelogind.so.0" {print $NF; exit}')
[ -n "$LIBELOGIND" ] || { echo "Missing libelogind.so.0 (xbps-install elogind)" >&2; exit 1; }
python3 -c 'import sys; d = open(sys.argv[1], "rb").read(); open(sys.argv[2], "wb").write(d.replace(b"libelogind.so.0\0", b"libsystemd.so.0\0", 1))' \
  "$(readlink -f "$LIBELOGIND")" /usr/local/lib/libsystemd.so.0
chmod 755 /usr/local/lib/libsystemd.so.0; ldconfig

echo "2) Socket activator, fake systemctl and runit service"
mkdir -p $LIBEXEC /etc/sv/easyanticheat_eos
gcc -O2 -o $LIBEXEC/eac-socket-activate "$DIR/eac-socket-activate.c"
install -m 755 "$DIR/systemctl" /usr/local/bin/systemctl
cat > /etc/sv/easyanticheat_eos/run <<'EOF'
#!/bin/sh
exec 2>&1
[ -x /usr/local/bin/easyanticheat_eos ] || exec sv down easyanticheat_eos
exec /usr/local/lib/eac-compat/eac-socket-activate /usr/local/bin/easyanticheat_eos
EOF
chmod 755 /etc/sv/easyanticheat_eos/run

echo "3) Epic's official EAC installer (standalone: for every game and launcher)"
curl -fsSL -o $SETUP https://modules-cdn.eac-prod.on.epicgames.com/service/linux_x64/easyanticheat_eos_setup
chmod +x $SETUP
PATH=/usr/local/bin:$PATH $SETUP install standalone --uid="${1:-1000}"
sleep 6
su -s /bin/sh "$(id -nu "${1:-1000}")" -c "$SETUP verify-installation standalone"

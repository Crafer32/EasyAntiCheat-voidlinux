#!/bin/sh
# Removes Easy Anti-Cheat and the compatibility pieces from install-service.sh. Run as root.
set -u
LIBEXEC=/usr/local/lib/eac-compat
if [ -x $LIBEXEC/easyanticheat_eos_setup ]; then
  PATH=/usr/local/bin:$PATH $LIBEXEC/easyanticheat_eos_setup uninstall standalone
fi
rm -f /var/service/easyanticheat_eos
sleep 6
rm -rf /etc/sv/easyanticheat_eos $LIBEXEC
rm -f /usr/local/bin/systemctl /usr/local/lib/libsystemd.so.0
ldconfig
echo "Removed."

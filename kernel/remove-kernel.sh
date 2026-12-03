#!/bin/sh
# Removes what install-kernel.sh added. Run as root.
set -u
WORK=${WORK:-/var/cache/easyanticheat-voidlinux}
ESP=$(bootctl --print-esp-path)
num=$(efibootmgr | sed -n 's/^Boot\([0-9A-F]\{4\}\)\* CachyOS EAC.*/\1/p')
[ -n "$num" ] && efibootmgr -b "$num" -B >/dev/null
if [ -f "$WORK/systemd-bootx64.efi.yours" ]; then
  cp "$WORK/systemd-bootx64.efi.yours" "$ESP/EFI/systemd/systemd-bootx64.efi"
  sbctl sign -s "$ESP/EFI/systemd/systemd-bootx64.efi"
fi
rm -f "$ESP/loader/entries/cachyos-eac.conf"
rm -rf "$ESP/EFI/cachyos-eac" /usr/lib/modules/*-cachyos-eac
rm -f /var/lib/sbctl/keys/custom/db/cachyos-eac-ca.der
echo "Removed. The CachyOS EAC CA stays in the firmware db (harmless)."
echo "If your loader.conf default pointed to cachyos-eac.conf, change it back."

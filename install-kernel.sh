#!/bin/sh
# CachyOS's Easy Anti-Cheat kernel on Void, next to your Void kernels. Run as root; re-run to update.
#   sudo sh install-kernel.sh [--main]   # --main: also replace your main systemd-boot
#   sudo sh install-kernel.sh --remove
# Never sign these files with your own key: EAC only accepts the CachyOS signature.
set -eu

MIRROR=${MIRROR:-https://mirror.cachyos.org/repo/x86_64/cachyos}
# CachyOS package signing key (https://wiki.cachyos.org)
CACHYOS_KEY=882DCFE48E2051D48E2562ABF3B607488DB35A47
EAC_OPTIONS="lockdown=integrity lsm=landlock,lockdown,yama,integrity,bpf iommu.passthrough=0 intel_iommu=on module.sig_enforce=1 sysctl.kernel.kexec_load_disabled=1"
PACKAGES="linux-cachyos-eac systemd-boot-cachyos-signed cachyos-eac-signing-key"
WORK=${WORK:-/var/cache/easyanticheat-voidlinux}   # downloads, backups (set WORK=... to change)

MAIN=0
DOWNLOAD_ONLY=0
for arg; do
  case "$arg" in
    --main) MAIN=1 ;;
    --download-only) DOWNLOAD_ONLY=1 ;;
    --remove)
      ESP=$(bootctl --print-esp-path)
      num=$(efibootmgr | sed -n 's/^Boot\([0-9A-F]\{4\}\)\* CachyOS EAC.*/\1/p')
      [ -n "$num" ] && efibootmgr -b "$num" -B >/dev/null
      if [ -f "$WORK/systemd-bootx64.efi.yours" ]; then
        cp "$WORK/systemd-bootx64.efi.yours" "$ESP/EFI/systemd/systemd-bootx64.efi"
        sbctl sign -s "$ESP/EFI/systemd/systemd-bootx64.efi"
      fi
      rm -rf "$ESP/loader/entries/cachyos-eac.conf" "$ESP/EFI/cachyos-eac" /usr/lib/modules/*-cachyos-eac
      echo "Removed (the CachyOS EAC CA stays in the db, harmless). Check loader.conf 'default'."
      exit 0 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

say() { printf '\n==> %s\n' "$*"; }

# --- 1. download and verify ---------------------------------------------------------------
say "Downloading the CachyOS EAC packages to $WORK"
mkdir -p "$WORK/db"
curl -fsSL -o "$WORK/cachyos.db" "$MIRROR/cachyos.db"
rm -rf "$WORK/db" && mkdir -p "$WORK/db"
tar -xf "$WORK/cachyos.db" -C "$WORK/db"
GNUPGHOME=$(mktemp -d); export GNUPGHOME
trap 'rm -rf "$GNUPGHOME"' EXIT
gpg -q --keyserver hkps://keyserver.ubuntu.com --recv-keys "$CACHYOS_KEY"
for pkg in $PACKAGES; do
  desc=$(ls -d "$WORK"/db/"$pkg"-[0-9]*/desc | sort -V | tail -n 1)
  file=$(sed -n '/%FILENAME%/{n;p}' "$desc")
  sum=$(sed -n '/%SHA256SUM%/{n;p}' "$desc")
  [ -f "$WORK/$file" ] || curl -fsSL -o "$WORK/$file" "$MIRROR/$file"
  curl -fsSL -o "$WORK/$file.sig" "$MIRROR/$file.sig"
  echo "$sum  $WORK/$file" | sha256sum -c - >/dev/null
  gpg -q --status-fd 1 --verify "$WORK/$file.sig" "$WORK/$file" 2>/dev/null \
    | grep -q "VALIDSIG $CACHYOS_KEY" || { echo "BAD SIGNATURE: $file" >&2; exit 1; }
  echo "   $file: checksum and CachyOS signature OK"
  ln -sf "$file" "$WORK/$pkg.pkg.tar.zst"
done
[ "$DOWNLOAD_ONLY" = 1 ] && exit 0

[ "$(id -u)" = 0 ] || { echo "Run as root (sudo)." >&2; exit 1; }
for tool in sbctl efibootmgr dracut bootctl; do
  command -v $tool >/dev/null || { echo "Missing: $tool (bootctl comes with systemd-boot)" >  command -v $tool >/dev/null || { echo "Missing: $tool (xbps-install $tool)" >&2; exit 1; }2; exit 1; }
done

ESP=$(bootctl --print-esp-path)
DEST=$ESP/EFI/cachyos-eac          # not /boot/vmlinuz-*: vkpurge deletes those
VERSION=$(tar --zstd -tf "$WORK/linux-cachyos-eac.pkg.tar.zst" | sed -n 's|^usr/lib/modules/\([^/]*\)/vmlinuz$|\1|p')

# --- 2. kernel, modules, initramfs ---------------------------------------------------------
say "Kernel $VERSION: modules in /usr/lib/modules, kernel and initramfs in $DEST"
if [ ! -d /usr/lib/modules/"$VERSION" ]; then
  tar --zstd -xf "$WORK/linux-cachyos-eac.pkg.tar.zst" -C / "usr/lib/modules/$VERSION"
fi
depmod -a "$VERSION"
mkdir -p "$DEST"
install -m 644 /usr/lib/modules/"$VERSION"/vmlinuz "$DEST/vmlinuz"
dracut --force --kver "$VERSION" "$DEST/initramfs.img"
for old in /usr/lib/modules/*-cachyos-eac; do      # keep only the current EAC kernel
  [ "$old" = /usr/lib/modules/"$VERSION" ] || rm -rf "$old"
done

# --- 3. CachyOS-signed systemd-boot ---------------------------------------------------------
say "CachyOS-signed systemd-boot in $DEST and firmware entry 'CachyOS EAC'"
tar --zstd -xOf "$WORK/systemd-boot-cachyos-signed.pkg.tar.zst" \
  usr/lib/systemd/boot/efi/systemd-bootx64.efi.signed > "$DEST/systemd-bootx64.efi"
if ! efibootmgr | grep -q "CachyOS EAC"; then
  part=$(findmnt -no SOURCE "$ESP")
  disk=/dev/$(lsblk -no PKNAME "$part")
  num=$(cat /sys/class/block/"$(basename "$part")"/partition)
  efibootmgr --create-only --disk "$disk" --part "$num" --label "CachyOS EAC" \
    --loader '\EFI\cachyos-eac\systemd-bootx64.efi' >/dev/null
fi
if [ "$MAIN" = 1 ]; then
  main_sdboot=$ESP/EFI/systemd/systemd-bootx64.efi
  if [ -f "$main_sdboot" ] && ! cmp -s "$DEST/systemd-bootx64.efi" "$main_sdboot"; then
    [ -f "$WORK/systemd-bootx64.efi.yours" ] || cp "$main_sdboot" "$WORK/systemd-bootx64.efi.yours"
    sbctl remove-file "$main_sdboot" >/dev/null 2>&1 || true   # a second signature breaks EAC
    cp "$DEST/systemd-bootx64.efi" "$main_sdboot"
    echo "   main systemd-boot replaced (yours saved in $WORK/systemd-bootx64.efi.yours)"
  fi
fi

# --- 4. boot entry ---------------------------------------------------------------------------
say "Boot entry $ESP/loader/entries/cachyos-eac.conf"
base=$(tr ' ' '\n' < /proc/cmdline | grep -vE '^(BOOT_IMAGE|initrd|lsm|lockdown|module\.sig_enforce|iommu\.passthrough|intel_iommu|sysctl\.kernel\.kexec_load_disabled)=' | tr '\n' ' ')
mkdir -p "$ESP/loader/entries"
cat > "$ESP/loader/entries/cachyos-eac.conf" <<ENTRY
title   Void Linux (CachyOS EAC kernel)
linux   /EFI/cachyos-eac/vmlinuz
initrd  /EFI/cachyos-eac/initramfs.img
options ${base}${EAC_OPTIONS}
ENTRY
cat "$ESP/loader/entries/cachyos-eac.conf"

# --- 5. CachyOS EAC CA in the Secure Boot db -------------------------------------------------
say "CachyOS EAC CA certificate in the Secure Boot db (your keys stay)"
mkdir -p /var/lib/sbctl/keys/custom/db
tar --zstd -xOf "$WORK/cachyos-eac-signing-key.pkg.tar.zst" \
  var/lib/sbctl/keys/custom/db/cachyos-eac-ca.der > /var/lib/sbctl/keys/custom/db/cachyos-eac-ca.der
if sbctl list-enrolled-keys | grep -q "CachyOS EAC CA"; then
  echo "   already enrolled"
else
  cat /sys/firmware/efi/efivars/db-d719b2cb-3d3a-4596-a3bc-dad00e67656f > "$WORK/db-before-eac.efivar"
  sbctl enroll-keys --append --partial db --custom --ignore-immutable
fi

say "Done. Next: Secure Boot ON (custom keys, NOT 'Standard'/factory keys), TPM and IOMMU on,"
echo "    then boot 'Void Linux (CachyOS EAC kernel)' through the CachyOS-signed systemd-boot."
echo "    Check with: sudo python3 eac-check.py"

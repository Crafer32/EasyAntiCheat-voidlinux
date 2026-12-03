# Easy Anti-Cheat (Linux v2) on Void Linux

Play Easy Anti-Cheat Linux v2 games (Fortnite, through the Epic Games Launcher + Proton) on
**Void Linux**, which Epic does not support: it is neither on Epic's list of trusted kernels
nor running systemd.

Tested on Void (glibc, x86_64), AMD Ryzen + Radeon, systemd-boot, sbctl:
EAC reports *"Easy Anti-Cheat successfully loaded"* and Battle Royale matches work.

> ⚠️ Unofficial. It only uses the official, unmodified binaries (CachyOS's signed kernel and
> Epic's EAC service), but Epic may change something and break it. Use at your own risk.

## What EAC Linux v2 requires, and how this repo solves it on Void

| Requirement | Problem on Void | Solution |
|---|---|---|
| Secure Boot + TPM 2.0 + IOMMU | — | Turn them on in the firmware |
| Kernel **and** boot manager signed by a key Epic trusts (not your own) | Void does not sign its kernels | [`kernel/`](kernel): CachyOS's EAC kernel and its signed systemd-boot, plus their CA in your db |
| `lockdown=integrity`, signed modules, kexec off, BPF LSM | — | Added to the kernel command line |
| EAC system service, started by **systemd** socket activation | Void uses runit; the installer needs `libsystemd.so.0` and `systemctl` | [`service/`](service): three small shims (below) |

## Requirements

- Void Linux x86_64, UEFI, TPM 2.0 (firmware TPM is fine), IOMMU enabled
- Secure Boot with **your own keys via `sbctl`** (`sbctl status` → Setup Mode: Disabled)
- Packages: `xbps-install sbctl efibootmgr dracut gcc curl gnupg zstd` and `bootctl` (systemd-boot)
- NVIDIA: the CachyOS EAC kernel has no NVIDIA modules for Void (DKMS modules are rejected). AMD/Intel GPUs work.

## Install

```sh
git clone https://github.com/Crafer32/EasyAntiCheat-voidlinux && cd EasyAntiCheat-voidlinux
sudo sh kernel/install-kernel.sh --main     # or without --main: separate firmware entry "CachyOS EAC"
sudo sh service/install-service.sh 1000      # uid of the player
```

Then:
1. Firmware: Secure Boot **on**, in custom-keys mode. **Do not** choose "Standard" or restore
   factory keys: that wipes your keys and the CachyOS one.
2. Boot **"Void Linux (CachyOS EAC kernel)"**. With `--main` it is in your normal systemd-boot
   menu. Without it, use the firmware boot menu → "CachyOS EAC".
3. `sudo python3 tools/eac-boot-check.py` must end with `All checks passed.`
4. Install the Epic Games Launcher (AppImage) and play.

To make it the default boot entry: `default cachyos-eac.conf` in `loader/loader.conf`.

## How it works

**Kernel ([`kernel/install-kernel.sh`](kernel/install-kernel.sh))**
- Downloads `linux-cachyos-eac`, `systemd-boot-cachyos-signed` and `cachyos-eac-signing-key` from
  the CachyOS repo, verifying checksum and the CachyOS GPG signature.
- Modules go to `/usr/lib/modules/<version>`; kernel and initramfs (Void's dracut) to
  `<ESP>/EFI/cachyos-eac/`, **not** `/boot/vmlinuz-*`, because `vkpurge` deletes those.
- Adds the *CachyOS EAC CA* to your Secure Boot db next to your keys
  (`sbctl enroll-keys --append --partial db --custom`).
- EAC checks the TPM event log: the boot must be verified **only** by the CachyOS EAC CA.
  So the kernel and systemd-boot are never signed with your key, and `--main` removes your main
  systemd-boot from `sbctl` so `sbctl sign-all` does not add a second signature.
- Re-run the script to update to the latest CachyOS EAC kernel.

**Service ([`service/`](service))** — EAC's service expects systemd to listen on the abstract
socket `@easyanticheat_eos` and start it when a game connects. Three small pieces imitate that:

| Piece | Where | What it does |
|---|---|---|
| `libsystemd-shim.c` | `/usr/local/lib/libsystemd.so.0` | Only the 3 functions EAC uses: `sd_listen_fds`, `sd_is_socket_unix`, `sd_notify` |
| `eac-socket-activate.c` | `/usr/local/lib/eac-compat/` | Listens on `@easyanticheat_eos` and, when a game connects, execs the service with the socket as fd 3 (`LISTEN_FDS=1`) |
| `systemctl` | `/usr/local/bin/systemctl` | Answers **only** the EAC installer (checks its parent process) and maps enable/stop to runit. Any other program gets "this system uses runit" |

The runit service is `/etc/sv/easyanticheat_eos`. Epic's own installer (downloaded from Epic's
CDN, unmodified) then installs `/usr/local/bin/easyanticheat_eos` and authorizes the user.

## Caveats

- With Secure Boot on, anything unsigned stops booting (other OSes, OpenCore…). Sign them with
  `sbctl sign -s <file>`, but never the CachyOS EAC kernel or its systemd-boot.
- Don't run `bootctl install` / `bootctl update` after `--main`: they put back an unsigned systemd-boot.
- If a game reinstalls EAC through `pkexec` and it fails (pkexec does not search `/usr/local/bin`),
  re-run `sudo sh service/install-service.sh`.
- Known issue: on one setup a second monitor looked washed out with the CachyOS kernel (likely RGB range).

## Troubleshooting: EAC error messages

What EAC shows when a requirement is missing (seen in Fortnite, Spanish client; English wording may differ):

| Situation | Message |
|---|---|
| Booted the normal Void kernel (no EAC options) | *"Este juego requiere que sysctl.kernel.kexec_load_disabled esté configurado en 1 al arrancar. Asegúrate de que aparezca en la línea de comandos del kernel."* — the game requires `sysctl.kernel.kexec_load_disabled=1` on the kernel command line. Boot the CachyOS EAC entry. |
| EAC service not installable (no systemd, before `service/`) | *"La instalación del servicio Easy Anti-Cheat ha fallado con el error 127"* — the setup cannot load `libsystemd.so.0`. Run `service/install-service.sh`. |

## Uninstall

```sh
sudo sh service/remove-service.sh
sudo sh kernel/remove-kernel.sh
```

## Credits

CachyOS for the signed EAC kernel and their
[guide](https://wiki.cachyos.org/configuration/easy_anti_cheat/); Epic for EAC Linux v2.

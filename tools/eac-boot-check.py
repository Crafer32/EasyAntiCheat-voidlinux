#!/usr/bin/env python3
"""Checks what Easy Anti-Cheat Linux v2 looks at. Run as root: sudo python3 tools/eac-boot-check.py

- Secure Boot on, TPM 2.0, IOMMU, lockdown, signed modules only, kexec disabled
- From the TPM event log: which Secure Boot db certificates verified the boot
  (it must be only 'CachyOS EAC CA'; your own 'Database Key' there means EAC will refuse)
- The Easy Anti-Cheat service socket
"""
import os
import struct
import subprocess

EV_EFI_BOOT_SERVICES_APPLICATION = 0x80000003
EV_EFI_VARIABLE_AUTHORITY = 0x800000E0
results = []


def check(name, ok, detail=""):
    results.append(ok)
    print(f"[{'OK' if ok else 'FAIL'}] {name}" + (f": {detail}" if detail else ""))


def read(path, default=""):
    try:
        with open(path, "rb") as f:
            return f.read()
    except OSError:
        return default.encode() if isinstance(default, str) else default


def cert_subject(der):
    r = subprocess.run(["openssl", "x509", "-inform", "DER", "-noout", "-subject"],
                       input=der, capture_output=True)
    return r.stdout.decode().strip().removeprefix("subject=") or "(unknown certificate)"


def boot_log():
    """Yields (pcr, type, event data) from the TCG2 crypto-agile event log."""
    d = read("/sys/kernel/security/tpm0/binary_bios_measurements", b"")
    if not d:
        return
    size = struct.unpack_from("<I", d, 28)[0]
    spec = d[32:32 + size]
    algs = {}
    for i in range(struct.unpack_from("<I", spec, 24)[0]):
        alg, length = struct.unpack_from("<HH", spec, 28 + 4 * i)
        algs[alg] = length
    p = 32 + size
    while p < len(d):
        pcr, typ, count = struct.unpack_from("<III", d, p)
        q = p + 12
        for _ in range(count):
            q += 2 + algs[struct.unpack_from("<H", d, q)[0]]
        esize = struct.unpack_from("<I", d, q)[0]
        yield pcr, typ, d[q + 4:q + 4 + esize]
        p = q + 4 + esize


sb = read("/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c", b"")
check("Secure Boot enabled", sb[-1:] == b"\x01")
check("TPM 2.0", read("/sys/class/tpm/tpm0/tpm_version_major").strip() == b"2")
check("IOMMU active", bool(os.listdir("/sys/class/iommu")) if os.path.isdir("/sys/class/iommu") else False)
check("lockdown=integrity", b"[integrity]" in read("/sys/kernel/security/lockdown"))
check("only signed modules", read("/sys/module/module/parameters/sig_enforce").strip() == b"Y")
check("kexec disabled", read("/proc/sys/kernel/kexec_load_disabled").strip() == b"1")
check("kernel", True, os.uname().release)

authorities, apps = [], []
for pcr, typ, ev in boot_log():
    if typ == EV_EFI_VARIABLE_AUTHORITY:
        name_len, data_len = struct.unpack_from("<QQ", ev, 16)
        data = ev[32 + 2 * name_len:32 + 2 * name_len + data_len]
        authorities.append(cert_subject(data[16:]))
    elif typ == EV_EFI_BOOT_SERVICES_APPLICATION:
        text = ev[32:].decode("utf-16-le", "ignore")
        apps.append("".join(c for c in text if c.isprintable() and c < "\uff00").strip().split("\\", 1)[-1])
if not authorities:
    check("TPM event log", False, "no Secure Boot authorities found (is Secure Boot on?)")
for a in authorities:
    good = "CachyOS EAC CA" in a or "Microsoft" in a   # Microsoft = GPU firmware, accepted
    check("boot verified by", good, a)
for a in apps:
    print(f"       loaded: \\{a}")

socket_ok = "@easyanticheat_eos" in read("/proc/net/unix").decode(errors="ignore")
check("EAC service socket @easyanticheat_eos", socket_ok)
print("\nAll checks passed." if all(results) else "\nSome checks failed.")

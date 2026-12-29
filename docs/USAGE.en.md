# Usage: Pull, Build, Install & Maintain

[简体中文](USAGE.md) | [Overview](../README.en.md)

This document is for first-time users of this repository, covering pulling, building, installing and long-term maintenance.

---

## 1. Prerequisites

| Dependency | Details |
|---|---|
| Arch Linux (`x86_64`) | Built for Arch official kernels |
| `base-devel` | Provides `make`, `patch`, `gcc`, etc.: `sudo pacman -S base-devel` |
| `dkms` | Provides DKMS tools and pacman hooks: `sudo pacman -S dkms` |
| `linux-headers` | **Must match the running kernel**: `sudo pacman -S linux-headers`. DKMS uses it to compile modules; install the matching headers after every `linux` upgrade |
| Supported Intel adapter | e.g. AX210 (`iwlwifi` + `iwlmvm`) with LAR-capable firmware |

Verify kernel/header match:

```bash
uname -r
ls -d /usr/lib/modules/$(uname -r)/build    # should exist
```

> **Secure Boot**: This host has `SecureBoot=0` and `CONFIG_MODULE_SIG_FORCE is not set`, so DKMS modules load directly. On machines with Secure Boot enforcing signature checks, generate and enroll a MOK for DKMS (first `dkms build` prompts automatically, or run `sudo dkms generate_mok` then `mokutil --import` and enroll at reboot). Otherwise unsigned modules are rejected.

---

## 2. Pull the Repository

```bash
git clone <repository-url> iwlwifi-force-mcc-dkms
cd iwlwifi-force-mcc-dkms
```

The repository ships the source tarball and patch, so **no network download of kernel sources is required**.

---

## 3. Build & Install

Run `makepkg` as a **non-root** user (never as root):

```bash
makepkg -si
```

- `-s`: auto-check/install missing dependencies (uses `sudo` for `dkms`, etc.);
- `-i`: install the built package via `pacman -U` (prompts for elevation).

Or split into steps for inspection:

```bash
makepkg -f                                  # build only, produces .pkg.tar.zst
pacman -Qlp iwlwifi-force-mcc-dkms-7.3.9-1-x86_64.pkg.tar.zst   # list files
sudo pacman -U --noconfirm iwlwifi-force-mcc-dkms-7.3.9-1-x86_64.pkg.tar.zst
```

During installation the `dkms` pacman hook runs `add → build → install → depmod` and triggers initramfs regeneration, typically taking tens of seconds.

---

## 4. Enable a Country Code

**Disabled by default** (`options iwlwifi force_mcc=CN` is commented in `/etc/modprobe.d/iwlwifi-force-mcc.conf`) to preserve upstream behaviour and comply with radio regulations.

Set your 2-letter **uppercase** ISO 3166 alpha-2 code (e.g. `CN` for mainland China):

```bash
sudo nano /etc/modprobe.d/iwlwifi-force-mcc.conf
# uncomment and adjust as needed:
# options iwlwifi force_mcc=CN
```

The parameter is read-only (`0444`) and applies at module load time, so reload the driver or reboot:

```bash
sudo modprobe -r iwlmvm iwlwifi
sudo modprobe iwlwifi
```

If the modules are in use and cannot be removed, rebooting is safest:

```bash
sudo reboot
```

---

## 5. Verify

Check whether the parameter is active:

```bash
cat /sys/module/iwlwifi/parameters/force_mcc     # expect CN
modinfo -F parm iwlwifi | grep force_mcc
```

Check whether the regdomain switched:

```bash
iw reg get
```

On success you should see something like (wiphy number varies):

```
phy#5 (self-managed)
country CN: DFS-UNSET
    ...
    (5735 - 5755 @ 80), (6, 22), (N/A), AUTO-BW, ...
    ...
```

Key points:
- The target wiphy changes from `country 00` to `country CN`;
- 5735–5835 MHz (channels 149–165) carry `(6, 22)` TX power with no `no IR` / `PASSIVE-SCAN`;
- `global country 00` remaining is **normal** (`self-managed` wiphy uses its own regd).

DKMS and module source:

```bash
dkms status
modinfo -F filename iwlwifi iwlmvm             # should point to /lib/modules/<kver>/updates/dkms/
```

Kernel log warnings:

```bash
journalctl -k --no-pager -b | grep -iE 'force_mcc|iwlwifi.*(country|regdomain|LAR|MCC)'
```

---

## 6. Start a 5 GHz Hotspot

With CN, 5150–5250 MHz (channels 36–48) is passive-scan / indoor-restricted; **choose channels 149 / 153 / 157 / 161 / 165** for a 5 GHz AP (20 MHz or a 40 MHz combination supported by your hotspot tool).

With NetworkManager:

```bash
nmcli device wifi hotspot ifname wlp3s0 con-name Hotspot5G \
  ssid My5G password 'yourpassword' band a channel 149
```

If the hotspot panel still fails, check whether it selected channels 36–48 or a DFS channel, and switch to 149–165.

---

## 7. Behaviour on Kernel Upgrades

When `sudo pacman -Syu` upgrades `linux` and `linux-headers`:

1. `70-dkms-upgrade.hook` removes the old kernel's DKMS modules before the transaction;
2. `70-dkms-install.hook` automatically runs `add → build → install → depmod` for the new kernel;
3. `options iwlwifi force_mcc=CN` is preserved thanks to `backup`.

**No manual action is required**; after rebooting into the new kernel the module is active. Confirm with `dkms status` that the new kernel entry is `installed`.

Notes:
- The matching `linux-headers` must be installed for the new kernel, otherwise DKMS build fails (`dkms status` may show `added` instead of `installed`);
- If future kernel iwlwifi internal APIs change incompatibly with the patch, update the source tarball and `force-mcc.patch` and bump `pkgver`/`pkgrel`, then rebuild.

---

## 8. Removal & Recovery

```bash
sudo pacman -Rns iwlwifi-force-mcc-dkms
sudo modprobe -r iwlmvm iwlwifi
sudo modprobe iwlwifi                        # or sudo reboot
```

On removal `71-dkms-remove.hook` removes the DKMS modules; after `depmod` the kernel's original `iwlwifi` / `iwlmvm` take effect again. `/etc/modprobe.d/iwlwifi-force-mcc.conf` is declared as `backup`, so it may remain as `.pacsave`; delete it if desired.

---

## 9. Troubleshooting

| Symptom | Cause / Fix |
|---|---|
| `makepkg` reports `linux-headers not found` or DKMS build fails | Install `linux-headers` matching `uname -r` |
| `force_mcc` inactive, `/sys/module/iwlwifi/parameters/force_mcc` empty | Config still commented, or driver not reloaded after loading; ensure `AUTOINSTALL`, then `sudo modprobe -r iwlmvm iwlwifi && sudo modprobe iwlwifi` |
| `iw reg get` still `country 00` | Check kernel log for `force_mcc` warnings: `firmware rejected MCC` means the firmware rejected that code (soft fallback, system intact); confirm a 2-letter uppercase code |
| `modprobe` rejects unsigned module (Secure Boot) | Enroll DKMS MOK or disable Secure Boot |
| `pacman -Qkk linux` reports 2 altered files | Standard DKMS override behaviour; safe to ignore, self-heals on kernel upgrade |
| `dkms status` shows `iwldvm`/`iwlmld` already installed warning | Unaffected modules skipped; harmless (see [ARCH_COMPLIANCE.en.md](ARCH_COMPLIANCE.en.md)) |
| 5 GHz hotspot still fails but `country CN` is active | Hotspot selected channels 36–48 or a DFS channel; switch to 149–165 |

---

## 10. Compliance Notice

`force_mcc` only aligns the firmware regdomain with your region; it does **not** bypass legal transmit limits. Only use channels and power levels authorized locally, and take responsibility for compliance.

---

## 11. Further Reading

- Installation guide: [INSTALL.en.md](../INSTALL.en.md)
- Systematic troubleshooting: [TROUBLESHOOTING.en.md](TROUBLESHOOTING.en.md)
- Test plan & verification criteria: [TESTING.en.md](TESTING.en.md)
- System requirements & ABI risk: [SYSTEM_REQUIREMENTS.en.md](SYSTEM_REQUIREMENTS.en.md)
- Development & maintenance: [DEVELOPMENT.en.md](DEVELOPMENT.en.md)
- Examples & verification script: [examples/README.en.md](../examples/README.en.md)

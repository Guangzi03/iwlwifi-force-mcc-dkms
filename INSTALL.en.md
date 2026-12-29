# Installation Guide

[简体中文](INSTALL.md) | [English](README.en.md)

> **Note**: This file is the repository's installation guide, **not** a pacman `${pkgname}.install` script. Per Arch DKMS packaging guidelines, this package deliberately has no `.install` script (it must not call `dkms` or load/unload modules there); all automation is handled by the pacman hooks shipped with `dkms`. See [docs/ARCH_COMPLIANCE.en.md](docs/ARCH_COMPLIANCE.en.md).

This guide is for building and installing from source. For the quick path see [README.en.md](README.en.md); for full usage and verification see [docs/USAGE.en.md](docs/USAGE.en.md).

---

## 1. System Requirements

- Arch Linux (`x86_64`) with matching kernel and `linux-headers`.
- `base-devel` and `dkms` installed.
- An Intel `iwlwifi`-supported adapter (e.g. AX210) with LAR-capable firmware.
- Run `makepkg` as a **non-root** user; only installation steps elevate.
- If Secure Boot enforces module signatures, enroll a MOK; ABI and kernel compatibility are detailed in [docs/SYSTEM_REQUIREMENTS.en.md](docs/SYSTEM_REQUIREMENTS.en.md).

One-line dependency setup (Arch):

```bash
sudo pacman -S --needed base-devel dkms linux-headers
```

---

## 2. Obtain the Sources

```bash
git clone <repository-url> iwlwifi-force-mcc-dkms
cd iwlwifi-force-mcc-dkms
```

The repository ships `iwlwifi-src-7.3.9-arch1.tar.zst` and `force-mcc.patch`, so **no network download of kernel sources is needed**.

> If your kernel is not `7.3.9-arch1-1`, regenerate the source tarball against your target kernel; see [docs/DEVELOPMENT.en.md](docs/DEVELOPMENT.en.md).

---

## 3. Build & Install

```bash
makepkg -si
```

`-s` installs missing dependencies, `-i` installs the built package via `pacman -U`. Or split into steps:

```bash
makepkg -f
sudo pacman -U --noconfirm iwlwifi-force-mcc-dkms-7.3.9-1-x86_64.pkg.tar.zst
```

During installation the `dkms` pacman hook runs `add → build → install → depmod` and regenerates the initramfs.

---

## 4. Enable a Country Code (Optional, Per Local Regulations)

Disabled by default. Edit `/etc/modprobe.d/iwlwifi-force-mcc.conf`, uncomment and set your two-letter **uppercase** ISO 3166 alpha-2 code:

```bash
sudo nano /etc/modprobe.d/iwlwifi-force-mcc.conf
# options iwlwifi force_mcc=CN
```

The config template and multi-region examples are in [examples/iwlwifi-force-mcc.conf.example](examples/iwlwifi-force-mcc.conf.example).

Reload the driver to apply:

```bash
sudo modprobe -r iwlmvm iwlwifi
sudo modprobe iwlwifi
# If the device is busy, run sudo reboot instead
```

---

## 5. Verify Installation

```bash
sh examples/verify-force-mcc.sh          # one-shot read-only verification (recommended)
iw reg get                               # target wiphy should show country CN
cat /sys/module/iwlwifi/parameters/force_mcc
dkms status
```

Sample expected output: [examples/iw-reg-get-verify.example.txt](examples/iw-reg-get-verify.example.txt); full criteria: [docs/TESTING.en.md](docs/TESTING.en.md).

---

## 6. Removal

```bash
sudo pacman -Rns iwlwifi-force-mcc-dkms
sudo modprobe -r iwlmvm iwlwifi && sudo modprobe iwlwifi   # or sudo reboot
```

`71-dkms-remove.hook` removes the DKMS modules and the in-tree driver takes effect again. Because of `backup`, `/etc/modprobe.d/iwlwifi-force-mcc.conf` may remain as `.pacsave`; delete it if desired.

---

## 7. Ongoing Maintenance

On kernel upgrades (`sudo pacman -Syu`), the `dkms` hooks automatically rebuild/reinstall for the new kernel — no manual action needed; make sure the matching `linux-headers` is installed. See [docs/USAGE.en.md](docs/USAGE.en.md#7-behaviour-on-kernel-upgrades) and [docs/TROUBLESHOOTING.en.md](docs/TROUBLESHOOTING.en.md).

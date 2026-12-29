# Arch Specification Compliance

[简体中文](ARCH_COMPLIANCE.md) | [Overview](../README.en.md)

This document checks the package against the officially consulted Arch documentation:

- [Arch package guidelines](https://wiki.archlinux.org/title/Arch_package_guidelines)
- [Creating packages](https://wiki.archlinux.org/title/Creating_packages)
- [PKGBUILD(5)](https://man.archlinux.org/man/PKGBUILD.5)
- [Makepkg(8)](https://man.archlinux.org/man/makepkg.8)
- [Kernel module package guidelines](https://wiki.archlinux.org/title/Kernel_module_package_guidelines)
- [DKMS package guidelines](https://wiki.archlinux.org/title/DKMS_package_guidelines)
- [alpm-hooks(5)](https://man.archlinux.org/man/alpm-hooks.5)
- [dkms(8)](https://man.archlinux.org/man/dkms.8) / [Dynamic Kernel Module Support (ArchWiki)](https://wiki.archlinux.org/title/Dynamic_Kernel_Module_Support)

---

## 1. General Packaging (Creating packages / PKGBUILD)

| Requirement | Implementation | Status |
|---|---|---|
| `PKGBUILD` is Bash-interpretable with required `pkgname`, `pkgver`, `pkgrel`, `arch` | All present: `pkgname=iwlwifi-force-mcc-dkms`, `pkgver=7.3.9`, `pkgrel=1`, `arch=('x86_64')` | ✅ |
| Use absolute `srcdir` / `pkgdir`, no hardcoded working dir | `prepare()` uses `${srcdir}/force-mcc.patch`; `package()` uses `${pkgdir}/...` | ✅ |
| `package()` required; `prepare()` for one-time patching after extraction | `prepare()` patches; `package()` lays out files | ✅ |
| `build()` & `package()` non-interactive (do not break `--log`) | Only non-interactive commands (patch / install / sed / cp) | ✅ |
| Install under `$pkgdir/usr/...`, **never** `/usr/local` | All under `${pkgdir}/usr/src/...` and `${pkgdir}/etc/modprobe.d/...`; no `/usr/local` | ✅ |
| `makepkg` run as **non-root** | Build runs as normal user; only `pacman -U` elevates | ✅ |
| `source` matches `sha256sums` for reproducibility | 4 source files with corresponding sha256, verified via `sha256sum` | ✅ |
| Output `pkgname-pkgver-pkgrel-arch.pkg.tar.zst` installable by `pacman -U` | Produced `iwlwifi-force-mcc-dkms-7.3.9-1-x86_64.pkg.tar.zst`, installed successfully | ✅ |
| User-editable config declared in `backup` | `backup=('etc/modprobe.d/iwlwifi-force-mcc.conf')` | ✅ |

---

## 2. Kernel Module Package Guidelines

| Requirement | Implementation | Status |
|---|---|---|
| Modules overriding in-tree ones belong in `/lib/modules/X.Y.Z-arch1-1/updates`, prioritized by `depmod` | All `DEST_MODULE_LOCATION` = `/updates`, installed to `/lib/modules/<kver>/updates/dkms/` | ✅ |
| Separate modules from supporting files to support multiple kernels | Modules built per kernel into `/lib/modules/<kver>/updates/`; supporting files (`dkms.conf`, modprobe conf) in shared `/usr/src/`, `/etc/modprobe.d/` | ✅ |
| Document relationship to upstream source | Source from `archlinux/linux` `v7.3.9-arch1`; patch only adds `force_mcc`; disabled by default, zero intrusion | ✅ |

---

## 3. DKMS Package Guidelines

| Requirement | Implementation | Status |
|---|---|---|
| Append `-dkms` to original package name | `pkgname=${_pkgname}-dkms`, `_pkgname=iwlwifi-force-mcc` | ✅ |
| Use `$_pkgname` for name without `-dkms` | Used | ✅ |
| Add `dkms` to `depends` | `depends=('dkms')` | ✅ |
| Prevent coexistence with competing packages overriding `iwlwifi` | `conflicts=('iwlwifi-lar-disable-dkms')` | ✅ |
| **Do not** include `linux-headers` or any header package in PKGBUILD | Not included; `linux-headers` is an optional dependency of `dkms`, installed by the user per kernel | ✅ |
| Install source to `/usr/src/PACKAGE_NAME-PACKAGE_VERSION` | `/usr/src/iwlwifi-force-mcc-7.3.9/` | ✅ |
| Recommend `PACKAGE_NAME=$_pkgname`, `PACKAGE_VERSION=$pkgver` | `PACKAGE_NAME="iwlwifi-force-mcc"`, `PACKAGE_VERSION="@PKGVER@"` substituted to `7.3.9` by `sed` | ✅ |
| No need to build module sources during packaging; defer to kernel-update hook | No `build()`; compilation handled by `dkms` hooks | ✅ |
| Patch in PKGBUILD or `dkms.conf` | Applied via `patch -Np1` in `prepare()` (an allowed path) | ✅ |
| **Do not** load/unload modules in `.install` | No `.install` file | ✅ |
| **Do not** call `dkms` in `.install` | No `.install` file; everything handled by `dkms` hooks | ✅ |
| `AUTOINSTALL="yes"` in `dkms.conf` | Set | ✅ |

---

## 4. pacman Hook Specification (alpm-hooks(5))

| Requirement | Implementation | Status |
|---|---|---|
| Hooks in `/usr/share/libalpm/hooks/` or `/etc/pacman.d/hooks/`, suffix `.hook` | Uses `dkms`-provided `/usr/share/libalpm/hooks/{70-dkms-install,70-dkms-upgrade,71-dkms-remove}.hook` | ✅ |
| `[Trigger]` with Operation/Type/Target, `[Action]` with When/Exec | Maintained by the `dkms` package, correct format | ✅ |
| `Depends` specifies hook dependency; `PostTransaction` after successful transaction | `Depends = dkms`; install hook is `PostTransaction` | ✅ |
| Do not duplicate hooks (avoid conflicts with `dkms` hooks) | No custom hooks; reuses official `dkms` hooks | ✅ |

---

## 5. DKMS Runtime (dkms(8))

| Point | Implementation | Status |
|---|---|---|
| Source tree & `dkms.conf` in `/usr/src/<module>-<module-version>` | `/usr/src/iwlwifi-force-mcc-7.3.9/` | ✅ |
| `dkms add` creates `/var/lib/dkms/.../source` symlink; `build` compiles in `/var/lib/dkms/.../build/` | Triggered by hooks; `dkms status` shows `installed` | ✅ |
| `dkms install` calls `depmod` on completion | Guaranteed by `dkms install` | ✅ |
| Secure Boot requires MOK signing | This host: `SecureBoot=0`, `CONFIG_MODULE_SIG_FORCE is not set`, no MOK needed; on Secure Boot hosts the user must enroll a MOK (see [USAGE.en.md](USAGE.en.md)) | ⚠️ environment-dependent |

---

## 6. Known Boundaries & Non-Blocking Observations

The following are documented as non-violations but recorded for transparency:

1. **`pacman -Qkk linux` reports 2 altered files**: DKMS moves the in-tree `iwlwifi.ko.zst` and `iwlmvm.ko.zst` when installing to `updates/dkms/`. Standard DKMS override behaviour; self-healed on kernel upgrade.
2. **DKMS warns `iwldvm.ko.zst` / `iwlmld.ko.zst` already installed (unversioned module)**: these modules are unaffected by the patch and skipped. This host has `CONFIG_MODVERSIONS is not set`, `force_mcc` is appended at the end of the shared struct (existing offsets unchanged), and AX210 uses `iwlmvm` (overwritten) — no ABI risk.
3. **Source baseline version binding**: `pkgver=7.3.9` corresponds to `v7.3.9-arch1`. DKMS rebuilds against updated kernels as long as the kernel's internal iwlwifi APIs remain compatible with this patch; breaking upstream API changes require updating the tarball and patch and bumping `pkgver`/`pkgrel`. Common to all source-level DKMS packages, not a defect of this package.

---

## 7. Further Reading

- License & notice: [LICENSE](../LICENSE)
- System requirements & ABI risk: [SYSTEM_REQUIREMENTS.en.md](SYSTEM_REQUIREMENTS.en.md)
- Design decisions & option comparison: [DESIGN.en.md](DESIGN.en.md)
- Development & coding conventions: [DEVELOPMENT.en.md](DEVELOPMENT.en.md)
- AUR submission, `.SRCINFO` consistency & kernel-upgrade maintenance SOP: [AUR_MAINTENANCE.en.md](AUR_MAINTENANCE.en.md)

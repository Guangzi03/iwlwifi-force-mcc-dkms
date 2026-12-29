# iwlwifi-force-mcc-dkms

English | [简体中文](README.md)

An Arch Linux **DKMS kernel module package** that adds a `force_mcc` module parameter to the Intel `iwlwifi` driver for manually specifying the firmware regulatory country code (ISO 3166 alpha-2). It solves the problem where **Intel LAR (Location-Aware Regulatory)** stalls at `country 00` with all 5 GHz channels marked `no IR`, preventing a 5 GHz access point from starting.

Based on the [Zhihu article by tianqi (技术白)](https://zhuanlan.zhihu.com/p/2089421246383577044) and the [Gitee project `tianqi256/iwlwifi-force-mcc`](https://gitee.com/tianqi256/iwlwifi-force-mcc), this implementation is adapted into a **soft-fallback**, **strictly validated**, **macro-centralized**, **standard DKMS package**, fully managed by `pacman` and automatically rebuilt/reinstalled on kernel updates.

---

## The Problem

On some Intel adapters (e.g. AX210 / `iwlwifi` + `iwlmvm`) under Arch Linux, when the firmware LAR fails to infer a regulatory domain, it stalls at:

```
phy#0 (self-managed)
country 00: DFS-UNSET
```

In this state all 5 GHz channels carry `no IR` (No Initiate Radiation): passive listening and STA association work, but **actively initiating radiation (beaconing as an AP) is forbidden**, so the hotspot panel reports activation failure. Because the wiphy is `self-managed`, `sudo iw reg set CN` has no effect; disabling LAR (`lar_disable=1`, removed since Linux 5.5; the AUR restoration patch crashes newer firmware) is an unacceptable risk.

The fix is not to fight LAR, but to proactively tell the firmware the correct country code via `MCC_UPDATE_CMD` during driver initialization, steering LAR to the desired regdomain. With `force_mcc=CN`, `iw reg get` shows `country CN` for that wiphy, and 5735–5835 MHz (channels 149–165) gain initiate-radiation capability.

---

## Features

| Feature | Details |
|---|---|
| **pacman-managed** | Standard `PKGBUILD` produces `iwlwifi-force-mcc-dkms-7.3.9-1-x86_64.pkg.tar.zst`; source, patch and config are all tracked in the pacman database (`pacman -Ql` / `-Qkk` / `-R`) |
| **Automatic rebuild on kernel updates** | Triggered by the pacman hooks shipped with `dkms`; no `.install` script, no manual intervention; modules install to `/lib/modules/<kver>/updates/dkms/` and take precedence via `depmod` |
| **Robustness** | Soft fallback: on firmware rejection or invalid input, only logs `IWL_WARN` and falls back to the upstream default LAR flow — never fails driver init or renders the device unusable; strict 2-letter uppercase ISO 3166 alpha-2 validation |
| **Clean coding** | Doxygen comments, full English identifiers, modular helper function, tunable parameters centralized as macros |
| **Safe by default** | `/etc/modprobe.d/iwlwifi-force-mcc.conf` is a `backup` file, disabled by default with a commented CN example; the user enables it per local regulations |
| **Reproducible source** | Ships a clean iwlwifi source tarball matching `v7.3.9-arch1` plus `force-mcc.patch`, verified with `sha256sums`; no network download of kernel sources needed |

---

## Core Principle at a Glance

```
modprobe iwlwifi force_mcc=CN
        │
        ▼
iwl_mvm_init_mcc()  [mvm/nvm.c]        ← driver init, mvm->mutex held
        │
        ├─ !iwl_mvm_is_lar_supported() ──► return 0 (keep upstream)
        │
        ▼
iwl_mvm_apply_forced_mcc()  [new modular helper]
        │
        ├─ empty / NULL ─────────────────► return (keep upstream LAR)
        ├─ not 2 uppercase A-Z ─────────► IWL_WARN + return (soft fallback)
        ├─ mvm->lar_regdom_set = false   (avoid scans while FW LAR unset)
        ├─ iwl_mvm_get_regdomain(wiphy, "CN", MCC_SOURCE_BIOS, NULL)
        │        └─ sends MCC_UPDATE_CMD; on success sets lar_regdom_set=true, mcc_src
        │        └─ firmware rejects (IS_ERR_OR_NULL) ─► IWL_WARN + return (soft fallback)
        ├─ regulatory_set_wiphy_regd_sync(wiphy, regd) + kfree(regd)
        │        └─ failure ─► IWL_WARN (soft fallback, void return)
        ▼
iwl_mvm_init_fw_regd(mvm, true)  [upstream default flow, continues]
        └─ replays current wiphy->regd->alpha2 (now CN) to firmware
           → does not overwrite; actually confirms CN a second time
```

For full rationale, per-file changes and robustness analysis, see [docs/ARCHITECTURE.en.md](docs/ARCHITECTURE.en.md); design decisions and option comparison: [docs/DESIGN.en.md](docs/DESIGN.en.md).

---

## Quick Start

Prerequisites: Arch Linux, `base-devel`, `dkms`, matching `linux-headers`, and running `makepkg` as a **non-root** user. See [INSTALL.en.md](INSTALL.en.md).

```bash
git clone <repository-url> iwlwifi-force-mcc-dkms
cd iwlwifi-force-mcc-dkms
makepkg -si                      # build and install (sudo prompt)
```

Enable your country code (per local regulations, e.g. CN for mainland China):

```bash
sudo sed -i 's/^# options iwlwifi force_mcc=CN/options iwlwifi force_mcc=CN/' \
  /etc/modprobe.d/iwlwifi-force-mcc.conf
sudo modprobe -r iwlmvm iwlwifi
sudo modprobe iwlwifi
iw reg get                       # expect phy#N (self-managed) country CN
```

One-shot read-only check: `sh examples/verify-force-mcc.sh`; full usage, verification and removal: [docs/USAGE.en.md](docs/USAGE.en.md).

> **Regulatory notice**: only transmit on channels authorized in your region. With CN, 5150–5250 MHz (channels 36–48) is passive-scan / indoor-restricted; use channels 149–165 for a 5 GHz AP. Verify and follow local regulations.

---

## Project Directory Structure

```
iwlwifi-force-mcc-dkms/
├── README.md / README.en.md        # bilingual overview & navigation
├── LICENSE                         # GPL-2.0 full text + bilingual notice
├── CHANGELOG.md / .en.md           # changelog
├── INSTALL.md / .en.md             # installation guide (not a pacman .install script)
├── PKGBUILD                        # Arch build script (makepkg entry)
├── dkms.conf                       # DKMS config (@PKGVER@ injected by PKGBUILD)
├── force-mcc.patch                 # core patch to iwlwifi sources (3 files)
├── iwlwifi-force-mcc.conf          # modprobe config template (commented, backup)
├── iwlwifi-src-7.3.9-arch1.tar.zst # clean source tarball for v7.3.9-arch1
├── .gitignore                      # excludes build artifacts and local kernel tree
├── Subpro/AUR/                     # AUR-only build files (PKGBUILD/.SRCINFO/LICENSE)
├── docs/                           # bilingual topic docs (see index)
└── examples/                       # configs, verification script, sample output
    ├── README.md / .en.md
    ├── iwlwifi-force-mcc.conf.example
    ├── verify-force-mcc.sh
    ├── verify-aur-srcinfo.sh
    └── iw-reg-get-verify.example.txt
```

Built packages (`*.pkg.tar.zst`) and the local kernel development tree `linux-src/` are excluded by `.gitignore`.

---

## Documentation Index (All Bilingual)

### Root Standard Files

| Document | English | 简体中文 |
|---|---|---|
| Overview | [README.en.md](README.en.md) | [README.md](README.md) |
| License (GPL-2.0 full text) | [LICENSE](LICENSE) | [LICENSE](LICENSE) |
| Changelog | [CHANGELOG.en.md](CHANGELOG.en.md) | [CHANGELOG.md](CHANGELOG.md) |
| Installation guide | [INSTALL.en.md](INSTALL.en.md) | [INSTALL.md](INSTALL.md) |

### `docs/` Topic Documents

| Topic | English | 简体中文 |
|---|---|---|
| Features, LAR principle, logic flow, robustness | [ARCHITECTURE.en.md](docs/ARCHITECTURE.en.md) | [ARCHITECTURE.md](docs/ARCHITECTURE.md) |
| Design goals, option comparison, design decisions | [DESIGN.en.md](docs/DESIGN.en.md) | [DESIGN.md](docs/DESIGN.md) |
| Directory structure, PKGBUILD logic, DKMS auto-rebuild | [PACKAGE_STRUCTURE.en.md](docs/PACKAGE_STRUCTURE.en.md) | [PACKAGE_STRUCTURE.md](docs/PACKAGE_STRUCTURE.md) |
| Arch packaging / kernel module / DKMS / hook compliance | [ARCH_COMPLIANCE.en.md](docs/ARCH_COMPLIANCE.en.md) | [ARCH_COMPLIANCE.md](docs/ARCH_COMPLIANCE.md) |
| Pull, build, install, enable, verify, remove | [USAGE.en.md](docs/USAGE.en.md) | [USAGE.md](docs/USAGE.md) |
| Systematic troubleshooting matrix | [TROUBLESHOOTING.en.md](docs/TROUBLESHOOTING.en.md) | [TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) |
| Development: local build, test flow, toolchain setup, coding conventions | [DEVELOPMENT.en.md](docs/DEVELOPMENT.en.md) | [DEVELOPMENT.md](docs/DEVELOPMENT.md) |
| Test plan, reproduction steps, verification criteria | [TESTING.en.md](docs/TESTING.en.md) | [TESTING.md](docs/TESTING.md) |
| System requirements, ABI risk, Secure Boot, compatibility matrix | [SYSTEM_REQUIREMENTS.en.md](docs/SYSTEM_REQUIREMENTS.en.md) | [SYSTEM_REQUIREMENTS.md](docs/SYSTEM_REQUIREMENTS.md) |
| Credits: references, authors, scope of reuse | [CREDITS.en.md](docs/CREDITS.en.md) | [CREDITS.md](docs/CREDITS.md) |
| AUR maintenance SOP: `.SRCINFO`, kernel upgrades, broken handling | [AUR_MAINTENANCE.en.md](docs/AUR_MAINTENANCE.en.md) | [AUR_MAINTENANCE.md](docs/AUR_MAINTENANCE.md) |

### `examples/`

| Content | Path |
|---|---|
| Examples guide | [examples/README.en.md](examples/README.en.md) / [README.md](examples/README.md) |
| modprobe config examples (multi-region) | [examples/iwlwifi-force-mcc.conf.example](examples/iwlwifi-force-mcc.conf.example) |
| One-shot read-only verification script (runtime) | [examples/verify-force-mcc.sh](examples/verify-force-mcc.sh) |
| AUR metadata consistency checker | [examples/verify-aur-srcinfo.sh](examples/verify-aur-srcinfo.sh) |
| `iw reg get` sample output | [examples/iw-reg-get-verify.example.txt](examples/iw-reg-get-verify.example.txt) |

---

## Verified On This Host

On kernel `7.3.9-arch1-1` + Intel AX210: after enabling `options iwlwifi force_mcc=CN` and reloading the driver, `iw reg get` showed `phy#5 (self-managed)` change from `country 00` to `country CN`, with 5735–5835 MHz (channels 149–165) gaining `(6, 22)` TX power and no `no IR` / `PASSIVE-SCAN`; `/sys/module/iwlwifi/parameters/force_mcc` was `CN`; no `force_mcc` / LAR warnings in the kernel log. `global country 00` remains unchanged as expected (`self-managed` wiphy uses its own regd).

---

## Credits & References

Thanks to the following projects and authors; scope of reuse is detailed in [docs/CREDITS.en.md](docs/CREDITS.en.md):

- **tianqi (技术白)**: Zhihu article "Intel 无线网卡 Linux 系统下开热点跑不满速？5GHz 无法开启的原因与完整解决方法" and Gitee project `tianqi256/iwlwifi-force-mcc` — the `force_mcc` idea and `MCC_UPDATE_CMD` mechanism (adapted here into soft fallback, strict validation and DKMS packaging).
- **weixin_29229261**: CSDN article "Linux下Intel AX200/AX210 5G热点失效？三种修复方案全解析" — problem symptoms and diagnostic background.
- **Arch Linux community**: kernel sources, DKMS and packaging guidelines.
- **Linux kernel / Intel contributors**: `iwlwifi` driver and firmware LAR mechanism.

---

## License & Official Docs

- License: [LICENSE](LICENSE) (`GPL-2.0-only OR BSD-3-Clause`; kernel sources GPL-2.0-only).
- Arch guidelines: [DKMS package guidelines](https://wiki.archlinux.org/title/DKMS_package_guidelines), [Kernel module package guidelines](https://wiki.archlinux.org/title/Kernel_module_package_guidelines), [Creating packages](https://wiki.archlinux.org/title/Creating_packages), [alpm-hooks(5)](https://man.archlinux.org/man/alpm-hooks.5), [dkms(8)](https://man.archlinux.org/man/dkms.8).

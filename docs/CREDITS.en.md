# Credits & References

[简体中文](CREDITS.md) | [Overview](../README.en.md)

This project builds on several open-source projects and technical articles. Below are the referenced projects, their authors, and the **exact scope of reuse**, to make attribution and boundaries explicit.

---

## 1. Core Implementation Inspiration

### tianqi (技术白) — Zhihu Article & Gitee Project

- **Zhihu article**: "Intel 无线网卡 Linux 系统下开热点跑不满速？5GHz 无法开启的原因与完整解决方法（AX200/AX201/AX203/AX210）", published 2026-10-02, author profile `https://www.zhihu.com/people/tianqi-25-52`, URL: `https://zhuanlan.zhihu.com/p/2089421246383577044`
- **Gitee project**: `https://gitee.com/tianqi256/iwlwifi-force-mcc` (GPL-2.0)

**Scope of reuse**:
- The `force_mcc` module-parameter idea: instead of disabling LAR, in `iwl_mvm_init_mcc()` call `iwl_mvm_get_regdomain(..., MCC_SOURCE_BIOS, NULL)` to send the target MCC to firmware.
- Root-cause analysis (Intel LAR / `country 00` / `no IR`), comparison of failing approaches (`lar_disable`, `iwlwifi-lar-disable-dkms`, hostapd LAR patch), and the 149–165 channel / compliance guidance.

**Differences & adaptations in this package**:
- Replaced the reference's hard `return -EIO` with **soft fallback** (`void` return + `IWL_WARN` + upstream LAR fallback), preventing driver init failure.
- Added **strict input validation** (only 2 uppercase A–Z letters via macro predicate, avoiding locale-sensitive `isalpha()`).
- Centralized rules into **Doxygen-documented macros** and an isolated modular helper `iwl_mvm_apply_forced_mcc()`; appended `force_mcc` at the end of the struct.
- Replaced manual `make`/`cp`/`depmod` with a **standard Arch DKMS package** (`PKGBUILD` + `dkms.conf` + pacman hooks), pacman-managed and auto-rebuilt on kernel upgrades.
- Added full bilingual documentation, examples and testing material.

---

## 2. Problem Background Reference

### weixin_29229261 — CSDN Blog

- **Article**: "Linux下Intel AX200/AX210 5G热点失效？三种修复方案全解析", published 2026-09-20, URL: `https://blog.csdn.net/weixin_29229261/article/details/166150191`

**Scope of reuse**: symptom classification (AP won't start / connects but fails / frequent drops), firmware & kernel version checks, `iw reg get` regdomain and DFS channel background. No fix code was taken from it.

---

## 3. Upstream & Ecosystem Projects

| Project / Source | Author / Maintainer | Scope of reuse |
|---|---|---|
| [archlinux/linux](https://github.com/archlinux/linux) `v7.3.9-arch1` | Arch Linux kernel team | Clean `drivers/net/wireless/intel/iwlwifi` source (distributed baseline) |
| Linux kernel `iwlwifi` driver | Linux kernel contributors, Intel Corporation | Upstream `iwl_mvm_init_mcc()`, `iwl_mvm_get_regdomain()`, `iwl_mvm_init_fw_regd()` |
| [dkms](https://github.com/dell/dkms) | Dell / DKMS maintainers | Dynamic kernel module build framework and pacman hooks |
| Arch Linux official docs | Arch Linux community | DKMS / Kernel module / Creating packages guidelines, `alpm-hooks(5)`, `dkms(8)` (see [ARCH_COMPLIANCE.en.md](ARCH_COMPLIANCE.en.md)) |
| [Kernel Bugzilla #206469](https://bugzilla.kernel.org/show_bug.cgi?id=206469) / [#205695](https://bugzilla.kernel.org/show_bug.cgi?id=205695) | Kernel community | Background on `lar_disable` removal and firmware crash |
| [AUR iwlwifi-lar-disable-dkms](https://aur.archlinux.org/packages/iwlwifi-lar-disable-dkms) | AUR maintainer | Counter-example (firmware crash risk on new firmware) |
| [tildearrow: making hostapd LAR-friendly](https://tildearrow.org/?p=post&month=7&year=2022&item=lar) | tildearrow | Counter-example (scan-trigger depends on environment) |
| [Keep a Changelog](https://keepachangelog.com/) | Keep a Changelog community | `CHANGELOG.en.md` format convention |

---

## 4. License Attribution

- Kernel sources and the patch derivative are GPL-2.0-only (some upstream files are BSD-3-Clause or dual-licensed per their headers); full text in [LICENSE](../LICENSE).
- Upstream copyright belongs to the respective authors; this package makes no ownership claim over upstream code.

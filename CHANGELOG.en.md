# Changelog

[简体中文](CHANGELOG.md) | [English](README.en.md)

This project follows the [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) convention. The version tracks the upstream kernel source baseline `v7.3.9-arch1` (`pkgver`), with `pkgrel` as the packaging revision.

---

## [Unreleased] - 2026-12-29

### Added
- AUR-ready build directory `Subpro/AUR/` (`PKGBUILD` / `.SRCINFO` / `LICENSE`) with `source` pinned to a fixed GitHub tag, installable via `yay -S iwlwifi-force-mcc-dkms`.
- `conflicts=('iwlwifi-lar-disable-dkms')` in both local and AUR PKGBUILDs to prevent module clashes with the competing iwlwifi LAR DKMS package.
- Immutable `_tag='v7.3.9-1'` constant decoupling AUR `source` URLs from `pkgver`/`pkgrel`, so routine `pkgrel` bumps no longer require a new tag (avoiding 404s).
- Read-only AUR metadata consistency checker `examples/verify-aur-srcinfo.sh` (`.SRCINFO` vs `PKGBUILD`, tag decoupling, source/sha256sums alignment; `--online` optionally verifies remote sources).
- Bilingual `docs/AUR_MAINTENANCE.md`: AUR maintenance SOP covering the `.SRCINFO` rule, major kernel upgrade checklist, upstream LAR refactoring / broken-state handling, and initial submission.

### Documentation
- Synced directory trees, documentation indexes and cross-references in README, `PACKAGE_STRUCTURE`, `DEVELOPMENT`, `ARCH_COMPLIANCE` and `examples/README` (bilingual).

---

## [7.3.9-1] - 2026-12-29

### Added
- New `force_mcc` module parameter (`charp`, read-only `0444`) to manually specify the firmware LAR country code (two uppercase ISO 3166 alpha-2 letters).
- New modular helper `iwl_mvm_apply_forced_mcc()` and 3 tunable macros (`IWLWIFI_FORCE_MCC_CODE_LENGTH`, `IWLWIFI_FORCE_MCC_SOURCE`, `IWLWIFI_FORCE_MCC_IS_UPPER_LETTER`), centralized in `mvm/nvm.c`.
- Standard DKMS packaging: `PKGBUILD`, `dkms.conf`, `iwlwifi-src-7.3.9-arch1.tar.zst`; output `iwlwifi-force-mcc-dkms-7.3.9-1-x86_64.pkg.tar.zst` managed by pacman.
- New `/etc/modprobe.d/iwlwifi-force-mcc.conf` (`backup` file), disabled by default with a commented CN example and regulatory notice.
- Complete bilingual documentation: root `README`, `LICENSE`, `CHANGELOG`, `INSTALL`; 10 topic docs under `docs/`; example configs, verification script and sample outputs under `examples/`.
- New `.gitignore` excluding build artifacts and the local kernel development tree.

### Robustness / Design
- Soft fallback: on firmware rejection, invalid input, or regdomain-set failure, only logs `IWL_WARN` and falls back to the upstream default LAR flow — never fails driver initialization.
- Strict validation: accepts only empty or 2 uppercase A–Z letters, avoiding locale-sensitive `isalpha()`.
- LAR is not disabled, avoiding firmware crashes on newer firmware; after a successful forced MCC, upstream `iwl_mvm_init_fw_regd()` confirms rather than overwrites it.
- `force_mcc` appended at the end of `struct iwl_mod_params`, keeping existing member offsets unchanged.

### Verified
- On host `7.3.9-arch1-1` + Intel AX210: with `force_mcc=CN`, `phy#5 (self-managed)` changed from `country 00` to `country CN`; 5735–5835 MHz (channels 149–165) have no `no IR` / `PASSIVE-SCAN` and show `(6, 22)` TX power.
- `dkms status` is `installed`; `modinfo`/`modprobe` load the `updates/dkms` version; no `force_mcc` / LAR warnings in the kernel log.

### References
- Implementation approach inspired by Zhihu author tianqi (技术白) and the Gitee project `tianqi256/iwlwifi-force-mcc`, adapted into a soft-fallback, strictly validated, macro-driven standard DKMS package; see [docs/CREDITS.en.md](docs/CREDITS.en.md).

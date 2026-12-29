# Development Guide

[简体中文](DEVELOPMENT.md) | [Overview](../README.en.md)

This guide is for maintainers and contributors: toolchain setup, source-tree management, local build and test flow, patch iteration, and coding conventions. Test plan and verification criteria are in [TESTING.en.md](TESTING.en.md).

---

## 1. Toolchain Setup

```bash
sudo pacman -S --needed base-devel dkms linux-headers git patch zstd
# Optional: pacman-contrib provides updpkgsums (refreshes PKGBUILD checksums)
```

- `base-devel`: `make`, `gcc`, `patch`, `sed`, …
- `dkms`: dynamic kernel module framework and pacman hooks;
- `linux-headers`: headers matching the running kernel (`/usr/lib/modules/$(uname -r)/build`);
- `zstd`: `.tar.zst` / `.pkg.tar.zst` handling;
- `pacman-contrib` (optional): provides `updpkgsums`; without it, fill hashes manually with `sha256sum`;
- For clang/LLVM-built kernels, also install `clang llvm lld` and use `LLVM=1`.

Verify kernel & toolchain:

```bash
uname -r
zcat /proc/config.gz | grep -E 'CC_VERSION_TEXT|MODVERSIONS|MODULE_SIG_FORCE'
ls -d /usr/lib/modules/$(uname -r)/build
```

---

## 2. Source Tree & Tarball Management

The repository ships `iwlwifi-src-7.3.9-arch1.tar.zst` (clean source, top level `drivers/`). To update the source baseline for a new kernel version:

```bash
# Clone the archlinux/linux tag matching uname -r (sparse iwlwifi)
git clone --depth 1 --branch v7.3.9-arch1 --filter=blob:none --sparse \
  https://github.com/archlinux/linux.git linux-src
cd linux-src
git sparse-checkout set drivers/net/wireless/intel/iwlwifi

# Apply patch at kernel root and verify local build (see §3)
patch -Np1 -i ../force-mcc.patch

# Restore pristine and regenerate tarball (no .cmd/.o/.ko leftovers!)
git clean -fdx drivers/net/wireless/intel/iwlwifi
git checkout -- drivers/net/wireless/intel/iwlwifi
tar --zstd -cf ../iwlwifi-src-7.3.9-arch1.tar.zst drivers/net/wireless/intel/iwlwifi
```

`linux-src/` is excluded by `.gitignore` and not tracked.

---

## 3. Local Build Verification

From the patched kernel source root `linux-src/`, build selected objects against the running kernel's build tree (faster than full modules, and avoids bulk-build environment limits):

```bash
cd linux-src
KDIR=/usr/lib/modules/$(uname -r)/build
make -C "$KDIR" M=$PWD/drivers/net/wireless/intel/iwlwifi iwl-drv.o mvm/nvm.o
```

- Expect zero errors and zero warnings; add `LLVM=1` for LLVM-built kernels.
- Full module build: `make -C "$KDIR" M=$PWD/drivers/net/wireless/intel/iwlwifi modules`.

---

## 4. Packaging & Installation Flow

```bash
# 1. After editing force-mcc.patch / PKGBUILD / dkms.conf, refresh hashes
sha256sum iwlwifi-src-7.3.9-arch1.tar.zst force-mcc.patch dkms.conf iwlwifi-force-mcc.conf
# Fill the output into PKGBUILD's sha256sums (or use updpkgsums if pacman-contrib is installed)

# 2. Build as non-root
makepkg -f --clean

# 3. Check package cleanliness (no .cmd/.o/.ko/.mod leftovers, no /usr/local)
tar --zstd -tvf iwlwifi-force-mcc-dkms-*.pkg.tar.zst | grep -E '\.(cmd|o|ko|mod)$' || echo clean

# 4. Install (dkms hook auto add/build/install/depmod)
sudo pacman -U --noconfirm iwlwifi-force-mcc-dkms-*.pkg.tar.zst

# 5. Check DKMS & parameter
dkms status
modinfo -F parm iwlwifi | grep force_mcc
```

After patch/PKGBUILD changes, bump `pkgrel` and record the change in [CHANGELOG.en.md](../CHANGELOG.en.md).

---

## 5. Coding Conventions (Mandatory)

To support clangd / C/C++ IntelliSense and long-term maintenance, patch code must follow:

| Convention | Requirement | Example |
|---|---|---|
| Doxygen comments | `@brief` / `@param[in]` / `@return` / `@note` on struct fields, macros and functions | `iwl_mvm_apply_forced_mcc()` in `force-mcc.patch` |
| Full English identifiers | Prefer full words; abbreviations need a Doxygen note | `forced_country_code`, `regulatory_domain`, `apply_status` |
| Modularity | Extract standalone logic into `static` helpers | `iwl_mvm_apply_forced_mcc(struct iwl_mvm *mvm)` |
| Macro-defined parameters | No hardcoded tunable rules; centralize as macros | `IWLWIFI_FORCE_MCC_CODE_LENGTH`, `IWLWIFI_FORCE_MCC_SOURCE` |
| Robustness | Soft fallback (`void` + `IWL_WARN`), never fail initialization | See [DESIGN.en.md](DESIGN.en.md) D1 |

Scripts/examples should likewise use full English identifiers and clear comments (see `examples/verify-force-mcc.sh`).

---

## 6. Test Flow

After each change, follow [TESTING.en.md](TESTING.en.md): build verification → package cleanliness → install & DKMS status → parameter & regdomain → hotspot test → kernel upgrade simulation (if feasible).

---

## 7. Repository Maintenance Tips

- Before committing, run `sh examples/verify-force-mcc.sh` and §3/§4 checks;
- When changing AUR metadata, run `makepkg --printsrcinfo > .SRCINFO` first, then `bash examples/verify-aur-srcinfo.sh --online`; see [AUR_MAINTENANCE.en.md](AUR_MAINTENANCE.en.md) for AUR submission, kernel upgrades and broken-state handling;
- Keep bilingual docs in sync;
- Update [CREDITS.en.md](CREDITS.en.md) when changing references;
- Update [SYSTEM_REQUIREMENTS.en.md](SYSTEM_REQUIREMENTS.en.md) when changing kernel baseline, ABI or compliance notes.

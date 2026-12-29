# System Requirements & ABI Risk Assessment

[简体中文](SYSTEM_REQUIREMENTS.md) | [Overview](../README.en.md)

This document specifies the system environment required to build and run this package, and systematically assesses ABI, kernel compatibility and Secure Boot risks.

---

## 1. Runtime Requirements

| Item | Requirement | Notes |
|---|---|---|
| Distribution | Arch Linux (`x86_64`) | Guidelines/hooks target Arch; Arch derivatives (e.g. CachyOS) need toolchain adjustments |
| Kernel | Source baseline `7.3.9-arch1`; running kernel same or compatible | DKMS rebuilds against the current kernel; update baseline on breaking internal API changes |
| `linux-headers` | Must exactly match the running kernel | DKMS builds against `/usr/lib/modules/$(uname -r)/build` |
| Build tools | `base-devel` (`make`, `patch`, `gcc`, `sed`, …) | Required by `makepkg` |
| DKMS | `dkms` (tools + pacman hooks) | Sole explicit `depends` in `PKGBUILD` |
| Wireless adapter | Intel `iwlwifi`-supported, LAR mechanism (e.g. AX200/AX201/AX203/AX210) | Non-LAR firmware takes the upstream path; parameter is inert but harmless |
| Firmware | Supports `MCC_UPDATE_CMD` and the target country MCC | Soft fallback on firmware rejection |
| Privileges | Normal user for build; root (sudo) for install / module reload | `makepkg` must not run as root |
| Secure Boot | MOK signing required if `CONFIG_MODULE_SIG_FORCE=y` or kernel lockdown | See §4 |

---

## 2. Compiler & Kernel Build Toolchain Match

- The host kernel `7.3.9-arch1-1` is **GCC-built** (`vermagic: ... SMP preempt mod_unload`); DKMS's default `make` uses GCC — matched.
- If the target kernel is **clang/LLVM-built** (e.g. CachyOS or custom kernels), module builds need `LLVM=1` and a matching toolchain, otherwise `-mllvm` errors or vermagic mismatch occur. Check `/proc/config.gz` `CONFIG_CC_VERSION_TEXT` or `modinfo` vermagic.

---

## 3. ABI & Kernel Compatibility Risks

### 3.1 ABI Impact of This Patch

- `char *force_mcc;` is appended at the **end** of `struct iwl_mod_params`; all existing member offsets are unchanged.
- `iwlwifi_mod_params` is an exported symbol (`IWL_EXPORT_SYMBOL`) from `iwlwifi.ko`, referenced across `dvm/` (9), `mvm/` (11), `mld/` (6) files.
- DKMS only overwrites `iwlwifi` and `iwlmvm` whose binaries changed; unchanged `iwldvm`/`iwlmld` are skipped (`already installed (unversioned module)`).

**Risk assessment**:

| Condition | Host state | Impact |
|---|---|---|
| `CONFIG_MODVERSIONS` (exported-symbol CRC) | `# CONFIG_MODVERSIONS is not set` | No CRC mismatch rejection |
| `force_mcc` position | End of struct | Existing offsets unchanged; stock `iwldvm`/`iwlmld` access compatible |
| opmode actually used | AX210 uses `iwlmvm` (overwritten) | `iwldvm`/`iwlmld` not loaded |
| `CONFIG_MODULE_SIG_FORCE` | Not set | Unsigned DKMS modules load normally |

Conclusion: **no practical ABI risk in the current environment**. If a future kernel enables `CONFIG_MODVERSIONS` and exported-symbol CRCs change with the struct, rebuild all 4 modules (see [ARCH_COMPLIANCE.en.md](ARCH_COMPLIANCE.en.md) known boundaries).

### 3.2 Kernel Upgrades & Source Baseline

- `pkgver=7.3.9` corresponds to `v7.3.9-arch1`; DKMS rebuilds **the same source** against new kernels.
- Rebuild succeeds as long as the kernel's internal iwlwifi APIs stay compatible; breaking upstream API changes require updating the source tarball and `force-mcc.patch` and bumping `pkgver`/`pkgrel`.
- Common to all source-level DKMS packages, not a defect of this package.

### 3.3 `pacman -Qkk linux` 2 Altered Files

When DKMS installs `iwlwifi.ko.zst` and `iwlmvm.ko.zst` into `/lib/modules/<kver>/updates/dkms/`, it moves the in-tree same-named files, causing `pacman -Qkk linux` to report 2 altered files. Standard DKMS override behaviour; self-healed on kernel upgrade when `linux` restores the files and the dkms hook re-overrides them.

---

## 4. Secure Boot Requirements

- Host: `SecureBoot=0`, `CONFIG_MODULE_SIG_FORCE is not set` — no MOK needed.
- On machines with Secure Boot enforcing signature checks, unsigned DKMS modules are rejected. Options:
  1. Generate and enroll a MOK: `sudo dkms generate_mok`, then `mokutil --import` and enroll at reboot;
  2. Or disable Secure Boot (reduces security; not recommended).
- Per ArchWiki, DKMS module load failure under kernel lockdown / enforced signing is expected security behaviour.

---

## 5. Regulatory Environment

- `force_mcc` only aligns the firmware regdomain with the user-specified country; it does **not** bypass legal transmit limits.
- CN example: 5150–5250 MHz (channels 36–48) is `PASSIVE-SCAN`/`NO-OUTDOOR`; use channels 149–165 for a 5 GHz AP.
- The 6 GHz band is out of scope. Users must verify the country code and channels allowed locally.

---

## 6. Compatibility Matrix (Host-Verified + Reference-Verified)

| Environment | Adapter | Kernel | Build toolchain | Status |
|---|---|---|---|---|
| This host (Arch) | Intel AX210 | `7.3.9-arch1-1` | GCC | ✅ Verified: `force_mcc=CN`, 149–165 AP usable |
| Reference (tianqi) | Intel AX203 | `7.2.8-2-cachyos` | clang/LLVM (`LLVM=1`) | ✅ Verified by reference article: 149/80 MHz AP |

Other Intel AX series and kernels should work analogously given API compatibility; test results welcome (criteria in [TESTING.en.md](TESTING.en.md)).

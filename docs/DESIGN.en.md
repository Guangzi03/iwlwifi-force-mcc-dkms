# Design Document

[简体中文](DESIGN.md) | [Overview](../README.en.md)

This document records the design goals, constraints, candidate-option comparison and key design decisions (Design Decision Record) — i.e. "why it is implemented this way". Implementation details are in [ARCHITECTURE.en.md](ARCHITECTURE.en.md); packaging mechanics in [PACKAGE_STRUCTURE.en.md](PACKAGE_STRUCTURE.en.md).

---

## 1. Design Goals

1. **Unlock 5 GHz AP**: let adapters stalled at `country 00` by Intel LAR act as an AP on authorized 5 GHz channels (149–165 for CN).
2. **Do not break firmware stability**: never fight or disable LAR, avoiding crashes on newer firmware.
3. **Zero intrusion by default**: with no parameter set, behaviour is identical to upstream; never set a country code on the user's behalf (compliance is the user's responsibility).
4. **Graceful degradation**: no abnormal input or firmware rejection may render the wireless device unusable.
5. **pacman-managed + auto-rebuild on kernel updates**: deliver as a standard Arch DKMS package, tracked by pacman, no manual steps on kernel upgrade.
6. **Maintainable, readable, reproducible**: follow Doxygen / full English identifiers / modularity / macro conventions; ship clean sources and checksums.

---

## 2. Constraints & Preconditions

- Applies only to LAR-capable `iwlmvm` (`iwl_mvm_is_lar_supported(mvm)` true); non-LAR firmware returns early, unaffected.
- `mvm->mutex` must be held to call `iwl_mvm_get_regdomain()` (kernel lockdep assertion).
- Whether the firmware accepts a given MCC is decided by the firmware; the driver can only request and soft-fall-back.
- The 6 GHz band is out of scope (also excluded by the reference article).
- Radio compliance is the user's responsibility by setting the correct country code; this package provides only the mechanism.

---

## 3. Candidate Option Comparison

| Option | Principle | Pros | Cons / Risks | Verdict |
|---|---|---|---|---|
| A. `iw reg set CN` | Set global cfg80211 regdomain | No compilation | Ineffective on `self-managed` wiphy; firmware MCC unchanged | ❌ Ruled out |
| B. Compile-free scan to trigger LAR | Actively scan 5 GHz networks so firmware learns country | No compilation, no risk | Still `country 00` after scanning on this host; unstable, depends on nearby APs | ❌ Failed in testing |
| C. `lar_disable=1` / AUR `iwlwifi-lar-disable-dkms` | Disable LAR, set regdomain manually | Straightforward idea | Removed since Linux 5.5; AUR restoration patch crashes firmware (`LINK_CONFIG_CMD`, Bugzilla #205695) on new kernels; driver/firmware LAR states diverge | ❌ Ruled out (high risk) |
| D. hostapd LAR patch (tildearrow) | Scan before starting AP to trigger LAR | No kernel change | Requires a nearby AP broadcasting its country code; repeated scans stayed at `country 00` in testing | ❌ Ruled out (environment-dependent) |
| E. External USB Wi-Fi adapter | Use an adapter not subject to LAR | No kernel changes | Extra hardware, not a software fix | ❌ Not a software solution |
| **F. `force_mcc` module parameter (adopted)** | In `iwl_mvm_init_mcc()`, send target MCC with `MCC_SOURCE_BIOS` | Does not disable LAR, no crash, safe by default, simple config | Community workaround; upstream fix still needs Intel firmware cooperation | ✅ **Adopted** |

Option F's essence: "don't fight LAR — give it the right country code." The driver already syncs MCC via `MCC_UPDATE_CMD` at startup; we only prioritize a user-supplied MCC during initialization.

---

## 4. Key Design Decisions (Decision Record)

### D1: Soft fallback instead of returning `-EIO`

- **Reference implementation**: returns `-EIO` on `IS_ERR_OR_NULL(regd)`, which propagates an error out of `iwl_mvm_init_mcc()` and may fail driver init, leaving the device unusable.
- **This package**: isolates forced MCC in `static void iwl_mvm_apply_forced_mcc()`; on error only logs `IWL_WARN` and returns, then continues the upstream default LAR flow.
- **Rationale**: an optional user parameter must never brick the device; a warning is enough to surface the problem in logs.

### D2: Strict 2-uppercase-A–Z validation

- **Reference implementation**: no format check; passes `force_mcc` straight to firmware.
- **This package**: validate `strlen == 2` and both chars in `'A'..'Z'` (macro `IWLWIFI_FORCE_MCC_IS_UPPER_LETTER`); invalid input logs `IWL_WARN` and is ignored.
- **Rationale**: avoids locale-sensitive `isalpha()`; ISO 3166 alpha-2 is 2 uppercase letters; fail early with a clear warning.

### D3: Macros centralized in `mvm/nvm.c`

- **Reference implementation**: rules scattered or hardcoded.
- **This package**: three Doxygen-documented macros (`IWLWIFI_FORCE_MCC_CODE_LENGTH`, `IWLWIFI_FORCE_MCC_SOURCE`, `IWLWIFI_FORCE_MCC_IS_UPPER_LETTER`) centralized in the file that uses them.
- **Rationale**: satisfies the "tunable parameters as macros" convention while avoiding leaking implementation details (e.g. MCC source enum) into the shared header `iwl-modparams.h` (header cohesion).

### D4: No early `return` on success

- **Decision**: after `iwl_mvm_apply_forced_mcc()` succeeds, continue with upstream `iwl_mvm_init_fw_regd(mvm, true)`.
- **Rationale**: that function reads the current `wiphy->regd->alpha2` (now `CN`) and replays it to firmware — a second confirmation, not an overwrite; it also preserves upstream state maintenance (`used_src`, `iwl_mvm_get_current_regdomain()`), minimizing divergence.

### D5: Standard DKMS package rather than copying `.ko` or custom hooks

- **Decision**: `PKGBUILD` + `dkms.conf` + `/usr/src/` source delivery, reusing `dkms`-shipped pacman hooks, no `.install` script.
- **Rationale**: fully compliant with Arch DKMS / Kernel module package guidelines; automatic rebuild on kernel upgrade; clean `pacman -R` removal; avoids custom hooks conflicting with `dkms` hooks.

### D6: `force_mcc` at struct end, read-only `0444`

- **Decision**: `char *force_mcc;` appended to `struct iwl_mod_params`; `module_param_named(..., charp, 0444)`.
- **Rationale**: existing field offsets unchanged (ABI-friendly, see [SYSTEM_REQUIREMENTS.en.md](SYSTEM_REQUIREMENTS.en.md)); not runtime-mutable, preventing state inconsistency.

### D7: Disabled by default + `backup` config

- **Decision**: modprobe config comments out `force_mcc` and is declared `backup`.
- **Rationale**: compliance first (allowed channels differ by country); preserves user edits on upgrade; reduces misuse risk.

---

## 5. Architectural Layers

```
┌─────────────────────────────────────────────────────────────┐
│ User layer: /etc/modprobe.d/iwlwifi-force-mcc.conf (backup) │
│             options iwlwifi force_mcc=CN                    │
├─────────────────────────────────────────────────────────────┤
│ Packaging/Automation: PKGBUILD → makepkg → pacman -U        │
│             dkms pacman hooks → dkms add/build/install/depmod│
├─────────────────────────────────────────────────────────────┤
│ Module-param layer: iwl-modparams.h (struct field)          │
│                     iwl-drv.c (module_param_named, 0444)    │
├─────────────────────────────────────────────────────────────┤
│ Core logic layer: mvm/nvm.c                                 │
│   iwl_mvm_init_mcc() → iwl_mvm_apply_forced_mcc()           │
│   → iwl_mvm_get_regdomain() → MCC_UPDATE_CMD → firmware     │
│   → regulatory_set_wiphy_regd_sync() → cfg80211 regdomain   │
└─────────────────────────────────────────────────────────────┘
```

---

## 6. Known Trade-offs & Limitations

- The firmware may later push an asynchronous LAR update (e.g. `iwl_mvm_rx_chub_update_mcc()`) and rewrite the wiphy regd; in the `country 00` scenario the firmware cannot infer a valid country, so this rarely triggers — a boundary shared with the reference approach.
- The source baseline is bound to `v7.3.9-arch1`; breaking upstream iwlwifi API changes in future kernels require updating the tarball and patch (see [SYSTEM_REQUIREMENTS.en.md](SYSTEM_REQUIREMENTS.en.md)).
- The patch changes only `iwlwifi`/`iwlmvm` binaries; unchanged `iwldvm`/`iwlmld` are skipped by DKMS (harmless, see [ARCH_COMPLIANCE.en.md](ARCH_COMPLIANCE.en.md)).

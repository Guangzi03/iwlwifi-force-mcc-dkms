# Features, Principle & Robustness Design

[简体中文](ARCHITECTURE.md) | [Overview](../README.en.md)

This document explains the features of `iwlwifi-force-mcc-dkms`, the underlying Intel LAR problem, the per-file logic flow of the patch, version highlights, robustness optimizations, and coding-convention compliance.

---

## 1. Root Cause: Intel LAR and `no IR`

### 1.1 What is LAR

Intel wireless firmware implements **LAR (Location-Aware Regulatory)**: the firmware autonomously infers the regulatory domain from scanned AP beacons, BIOS/platform-provided MCC (Mobile Country Code), etc., and decides channel TX power and whether active radiation is allowed. When LAR is active, `iw reg get` shows the wiphy as `(self-managed)`, meaning the firmware manages the regdomain itself and the kernel's `iw reg set` has no effect.

### 1.2 Why it fails

When the firmware can obtain neither an MCC from BIOS nor infer a reliable country from the environment, LAR stalls at:

```
phy#0 (self-managed)
country 00: DFS-UNSET
```

`country 00` is the "unset" world domain. In this state all 5 GHz channels carry `no IR` (No Initiate Radiation): passive listening and STA association are allowed, but **actively initiating radiation is forbidden**. Acting as an AP requires actively sending beacons and probe responses, so it always fails, and the hotspot panel reports activation failure.

Ruled-out causes: outdated firmware/kernel, `rfkill` blocks, NetworkManager unmanaged state, lack of AP-mode support. The compile-free workaround (actively scanning 5 GHz networks with `nmcli device wifi rescan` to trigger LAR learning) was also tested and failed: `iw reg get` stayed at `country 00`.

### 1.3 Why not disable LAR or use `iw reg set`

- `iw reg set CN` is ineffective on a `self-managed` wiphy; kernel regulatory hints do not change the MCC held by the firmware.
- Forcibly disabling LAR on newer firmware may cause firmware crashes — an unacceptable risk.

Hence the right approach is to **work with LAR by giving the firmware the correct country code**, letting the firmware switch its own regdomain.

---

## 2. Solution: the `force_mcc` Module Parameter

### 2.1 Design

Following the [Zhihu reference](https://zhuanlan.zhihu.com/p/2089421246383577044), in `iwl_mvm_init_mcc()` (the function that syncs the MCC/LAR regdomain with firmware during driver init), if the user supplies a country code via `force_mcc`, we call `iwl_mvm_get_regdomain(..., MCC_SOURCE_BIOS, ...)` to send `MCC_UPDATE_CMD` with the target MCC. The firmware parses the corresponding regdomain and replies; the driver installs it on the wiphy.

Key distinction: **LAR is not disabled** — we give LAR an authoritative initial input. This unlocks the target country's 5 GHz AP channels while avoiding the firmware-stability risk of disabling LAR.

### 2.2 Per-file Changes

The patch `force-mcc.patch` modifies 3 source files under `drivers/net/wireless/intel/iwlwifi/`:

#### (1) `iwl-modparams.h` — shared parameter struct

`struct iwl_mod_params` is shared by `iwlwifi`, `iwldvm`, `iwlmvm`. Adds a Doxygen-documented field:

```c
/**
 * @brief Forced Mobile Country Code (ISO 3166 alpha-2, e.g. "CN").
 *
 * When non-empty, iwl_mvm_init_mcc() asks the firmware for this
 * country's regulatory domain instead of relying on LAR auto-detection,
 * which unlocks 5 GHz AP channels when LAR stalls at country 00.
 * Empty or NULL preserves the upstream default behaviour.
 */
char *force_mcc;
```

The field is appended at the end of the struct so existing member offsets stay unchanged (ABI-friendly, see §5).

#### (2) `iwl-drv.c` — module parameter

```c
module_param_named(force_mcc, iwlwifi_mod_params.force_mcc, charp, 0444);
MODULE_PARM_DESC(force_mcc,
		 "Force firmware LAR country code (2 uppercase ISO 3166 alpha-2 letters, e.g. CN); empty keeps default");
```

- Type `charp` (string pointer), mode `0444` (read-only; set at load time only).
- Default `NULL`/empty string: disabled by default, preserving upstream behaviour.

#### (3) `mvm/nvm.c` — core logic

Tunable rules are centralized as macros in this file (for header cohesion):

```c
#define IWLWIFI_FORCE_MCC_CODE_LENGTH	2
#define IWLWIFI_FORCE_MCC_SOURCE	MCC_SOURCE_BIOS
#define IWLWIFI_FORCE_MCC_IS_UPPER_LETTER(character) \
	((character) >= 'A' && (character) <= 'Z')
```

- `IWLWIFI_FORCE_MCC_CODE_LENGTH`: ISO 3166 alpha-2 length (2), tunable.
- `IWLWIFI_FORCE_MCC_SOURCE`: MCC source reported to firmware (`MCC_SOURCE_BIOS`, authoritative platform hint), tunable.
- `IWLWIFI_FORCE_MCC_IS_UPPER_LETTER`: strict uppercase check, avoiding locale-dependent `isalpha()` and ambiguity from lowercase input.

Adds a modular helper `static void iwl_mvm_apply_forced_mcc(struct iwl_mvm *mvm)`, called in `iwl_mvm_init_mcc()` right after `if (!iwl_mvm_is_lar_supported(mvm)) return 0;`:

```c
/* Operator-forced MCC takes precedence over LAR auto-detection. */
iwl_mvm_apply_forced_mcc(mvm);
```

---

## 3. Logic Flow

```
iwl_mvm_init_mcc(mvm)                        [mvm/nvm.c]
│   precondition: mvm->mutex held (lockdep_assert_held in callee)
│   (TLV/NVM LAR capability conflict logs Info only, non-blocking)
├─ if (!iwl_mvm_is_lar_supported(mvm)) return 0
│
└─ iwl_mvm_apply_forced_mcc(mvm)             [new]
   ├─ forced_country_code = iwlwifi_mod_params.force_mcc
   ├─ empty/NULL ──────────────────────────► return (keep upstream)
   ├─ strlen != 2 || not all uppercase A-Z ► IWL_WARN + return (soft fallback)
   ├─ mvm->lar_regdom_set = false            (block scans while FW LAR unset)
   ├─ regulatory_domain = iwl_mvm_get_regdomain(
   │        wiphy, forced_country_code, IWLWIFI_FORCE_MCC_SOURCE, NULL)
   │    └─ iwl_mvm_update_mcc() → MCC_UPDATE_CMD → firmware reply
   │    ├─ success: lar_regdom_set = true; mcc_src = resp->source_id;
   │    │           iwl_mei_set_country_code()
   │    └─ IS_ERR_OR_NULL ─► IWL_WARN + return (soft fallback)
   ├─ apply_status = regulatory_set_wiphy_regd_sync(wiphy, regulatory_domain)
   ├─ kfree(regulatory_domain)
   └─ if (apply_status) IWL_WARN (soft fallback; void return)
│
└─ (upstream default flow continues)
   retval = iwl_mvm_init_fw_regd(mvm, true)
   └─ replays current wiphy->regd->alpha2 to firmware
      · if previous step wrote "CN": replays CN — confirms, does not overwrite
      · if previous step soft-fell-back: continues with upstream default regd
```

### 3.1 Call Sites & Timing

`iwl_mvm_init_mcc()` is called at two driver startup stages, both holding `mvm->mutex`:

1. `mvm/ops.c` — INIT ucode stage (after setting `REGULATORY_WIPHY_SELF_MANAGED`);
2. `mvm/fw.c` — RUN ucode stage (when not in Ct-kill).

Both stages apply the forced MCC so the RUN firmware also receives the target country code. `iwl_mvm_get_regdomain()` asserts `lockdep_assert_held(&mvm->mutex)`, satisfied by both call sites.

### 3.2 Role of `mvm->lar_regdom_set = false`

Matches upstream: blocks scans that might crash firmware while the LAR regdomain is unconfirmed. When `iwl_mvm_get_regdomain()` succeeds it sets this back to `true`; on soft fallback the upstream default flow handles the flag correctly.

---

## 4. Robustness Optimizations

| Design | Risk avoided |
|---|---|
| **Soft fallback (`void` return + `IWL_WARN`)** | On firmware rejection, parse failure, or `regulatory_set_wiphy_regd_sync` failure, only logs a warning and falls back to the upstream default LAR flow — **never returns an error from `iwl_mvm_init_mcc()`**, so driver init cannot fail and leave the wireless device unusable |
| **Strict 2-uppercase-A–Z validation** | Rejects `cn`, `C1`, `CHINA`, `CN\n` and other invalid/ambiguous inputs; avoids locale-sensitive `isalpha()`; deterministic behaviour; invalid parameters warn only |
| **Empty value is pass-through** | Zero intrusion when `force_mcc` is unset — identical to unpatched upstream |
| **Macro-centralized parameters** | Code length, MCC source and character predicate are all macros; tunable without touching runtime logic |
| **Field appended at struct end** | Existing `struct iwl_mod_params` member offsets unchanged, minimizing ABI impact |
| **LAR not disabled** | Avoids firmware crashes from disabling LAR on newer firmware; firmware state and cfg80211 regdomain stay consistent |
| **Clear ownership** | `regulatory_domain` is `kfree`'d immediately after `regulatory_set_wiphy_regd_sync`; no memory leak |
| **Read-only `0444` parameter** | Prevents runtime mutation that could desynchronize state |

---

## 5. Compatibility with Upstream Flow & ABI Analysis

### 5.1 Why `iwl_mvm_init_fw_regd(mvm, true)` does not overwrite `force_mcc`

That function (`mvm/mac80211.c`) essentially does:

```c
r = wiphy_dereference(mvm->hw->wiphy, mvm->hw->wiphy->regd);
if (!r) return -ENOENT;
...
regd = iwl_mvm_get_regdomain(mvm->hw->wiphy, r->alpha2, used_src, &changed);
```

It reads the **current wiphy regd**. On forced-MCC success, `regulatory_set_wiphy_regd_sync()` already set the wiphy to the target country (e.g. `CN`), so `r->alpha2` is `CN` and `init_fw_regd` replays `CN` to the firmware — a **second confirmation**, not an overwrite. This is why an early `return` on success is unnecessary.

### 5.2 ABI assessment of uncovered `iwldvm` / `iwlmld`

`dkms.conf` declares 4 built modules (`iwlwifi`, `iwldvm`, `iwlmvm`, `iwlmld`), but DKMS only overwrites `iwlwifi` and `iwlmvm` whose binaries changed, skipping unchanged `iwldvm`/`iwlmld` with `already installed (unversioned module)`. Although `iwlwifi_mod_params` is shared (referenced across `dvm`/`mvm`/`mld`),

- the new `force_mcc` field is at the **end** of the struct, so all existing offsets are unchanged;
- this host's kernel has `# CONFIG_MODVERSIONS is not set`, so no exported-symbol CRC mismatch;
- `CONFIG_MODULE_SIG_FORCE is not set` and SecureBoot=0, so DKMS modules load normally;
- AX210 uses `iwlmvm` (overwritten), and never loads `iwldvm`/`iwlmld`.

Therefore there is no ABI risk in the current configuration. A side effect is that DKMS moves the in-tree `iwlwifi.ko.zst` and `iwlmvm.ko.zst` to `updates/dkms/`, causing `pacman -Qkk linux` to report 2 altered files — standard DKMS override behaviour, self-healed on kernel upgrade when `linux` restores the files and the dkms hook re-overrides them.

### 5.3 Known Boundary

The firmware may still later push an MCC update asynchronously (e.g. `iwl_mvm_rx_chub_update_mcc()`) and rewrite the wiphy regd. This is inherent to LAR and shared by the reference approach; when LAR is stuck at `country 00`, the firmware cannot infer a valid country, so it typically does not push an override.

---

## 6. Coding-Convention Compliance

| Convention | Implementation |
|---|---|
| Doxygen comments | `struct iwl_mod_params.force_mcc`, all 3 macros, and `iwl_mvm_apply_forced_mcc()` include `@brief` / `@param[in]` / `@return` / `@note` for clangd / C/C++ IntelliSense |
| Full English identifiers | `forced_country_code`, `regulatory_domain`, `apply_status`; macros uppercase with `IWLWIFI_FORCE_MCC_` prefix |
| Modularity | Forced-MCC logic isolated in `static void iwl_mvm_apply_forced_mcc()`, not inlined into `iwl_mvm_init_mcc()` |
| Macro-defined parameters | `IWLWIFI_FORCE_MCC_CODE_LENGTH`, `IWLWIFI_FORCE_MCC_SOURCE`, `IWLWIFI_FORCE_MCC_IS_UPPER_LETTER` centralized in `mvm/nvm.c`, no hardcoded rules |

---

## 7. References

- Implementation reference: [zhuanlan.zhihu.com/p/2089421246383577044](https://zhuanlan.zhihu.com/p/2089421246383577044)
- Intel LAR / `no IR` / `self-managed` background: ArchWiki, linux-wifi-hotspot docs, and on-host `iw reg get` / `iw phy` observations
- Kernel source: `drivers/net/wireless/intel/iwlwifi/` of `archlinux/linux` `v7.3.9-arch1`

Full credits and scope of reuse: [CREDITS.en.md](CREDITS.en.md); design decisions and option comparison: [DESIGN.en.md](DESIGN.en.md).

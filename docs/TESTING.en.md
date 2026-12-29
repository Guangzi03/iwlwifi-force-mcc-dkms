# Test Plan, Reproduction Steps & Verification Criteria

[简体中文](TESTING.md) | [Overview](../README.en.md)

This document defines the test plan, reproduction steps and per-item verification criteria for maintainers and users, to be checked after build, upgrade or troubleshooting. Development flow: [DEVELOPMENT.en.md](DEVELOPMENT.en.md); troubleshooting: [TROUBLESHOOTING.en.md](TROUBLESHOOTING.en.md).

---

## 1. Test Environment

- Arch Linux `x86_64`, kernel `7.3.9-arch1-1` (GCC-built), `linux-headers 7.3.9.arch1-1`;
- Intel AX210 (`iwlwifi` + `iwlmvm`), firmware supporting LAR and `MCC_UPDATE_CMD`;
- `base-devel`, `dkms` installed; SecureBoot=0, `CONFIG_MODVERSIONS`/`CONFIG_MODULE_SIG_FORCE` unset.

---

## 2. Test Matrix

| ID | Test item | Type | Goal |
|---|---|---|---|
| T1 | Source & patch compile verification | Build | `iwl-drv.o`, `mvm/nvm.o` compile with zero errors/warnings |
| T2 | Package cleanliness & checksums | Build | No `.cmd`/`.o`/`.ko`/`.mod`, no `/usr/local`, matching `sha256sums` |
| T3 | Install & DKMS status | Install | `pacman -U` succeeds, `dkms status` = `installed` |
| T4 | Module parameter exposure | Function | `modinfo` and `/sys/module/iwlwifi/parameters/force_mcc` visible |
| T5 | Default behaviour (disabled) | Function | With no parameter, identical to upstream; zero intrusion |
| T6 | Forced country code active | Function | `force_mcc=CN` → `phy#N` = `country CN`, 149–165 no `no IR` |
| T7 | Soft fallback: invalid input | Robustness | Lowercase/overlong input logs `IWL_WARN`, ignored, device works |
| T8 | Soft fallback: firmware rejection | Robustness | Rejection logs `IWL_WARN`, falls back to default LAR, device usable |
| T9 | 5 GHz hotspot end-to-end | E2E | AP starts on 149–165, client connects and reaches internet |
| T10 | Auto-rebuild on kernel upgrade | Maintenance | Auto `installed` after upgrade, parameter persists after reboot |
| T11 | Removal & recovery | Maintenance | `pacman -Rns` restores in-tree driver |

---

## 3. Reproduction Steps

### 3.1 Build & Install (T1–T3)

```bash
cd iwlwifi-force-mcc-dkms
makepkg -f --clean
tar --zstd -tvf iwlwifi-force-mcc-dkms-*.pkg.tar.zst | grep -E '\.(cmd|o|ko|mod)$' || echo "T2 clean"
sudo pacman -U --noconfirm iwlwifi-force-mcc-dkms-*.pkg.tar.zst
dkms status                                     # T3: installed
```

### 3.2 Function & Robustness (T4–T8)

```bash
modinfo -F parm iwlwifi | grep force_mcc         # T4
sh examples/verify-force-mcc.sh                 # consolidated read-only check

# T5 default disabled: force_mcc commented in /etc/modprobe.d/iwlwifi-force-mcc.conf
# T6 enable CN:
sudo sed -i 's/^# options iwlwifi force_mcc=CN/options iwlwifi force_mcc=CN/' \
  /etc/modprobe.d/iwlwifi-force-mcc.conf
sudo modprobe -r iwlmvm iwlwifi && sudo modprobe iwlwifi
iw reg get                                      # phy#N should be country CN

# T7 invalid input (restore to CN afterwards):
sudo sed -i 's/force_mcc=CN/force_mcc=cn/' /etc/modprobe.d/iwlwifi-force-mcc.conf
sudo modprobe -r iwlmvm iwlwifi && sudo modprobe iwlwifi
journalctl -k --no-pager -b | grep force_mcc    # expect ignored warning
```

> T8 (firmware rejection) is conditional on firmware/country combination; passing means `firmware rejected MCC` appears in the log while the adapter stays usable.

### 3.3 End-to-End Hotspot (T9)

```bash
nmcli device wifi hotspot ifname <wireless-iface> con-name Hotspot5G \
  ssid My5G password 'yourpassword' band a channel 149
# Client should connect and reach the internet; use channels 149–165
```

### 3.4 Maintenance (T10–T11)

```bash
sudo pacman -Syu                                # T10: upgrade linux + linux-headers
dkms status                                     # new kernel should be installed
sudo reboot
sh examples/verify-force-mcc.sh

sudo pacman -Rns iwlwifi-force-mcc-dkms         # T11
sudo modprobe -r iwlmvm iwlwifi && sudo modprobe iwlwifi
modinfo -F filename iwlwifi                     # should return to kernel/... original
```

---

## 4. Pass Criteria

| ID | Pass criterion |
|---|---|
| T1 | `make` returns 0 with no error/warning |
| T2 | No build leftovers, no `/usr/local`; 4 sources' sha256 match `PKGBUILD` |
| T3 | `pacman -U` succeeds; `dkms status` contains `iwlwifi-force-mcc/7.3.9, <kver>, x86_64: installed` |
| T4 | `modinfo -F parm iwlwifi` shows `force_mcc:... (charp)`; `/sys/module/iwlwifi/parameters/force_mcc` readable |
| T5 | With empty parameter, `iw reg get` matches unpatched upstream LAR behaviour |
| T6 | Target wiphy = `country CN`; 5735–5835 MHz (149–165) no `no IR`/`PASSIVE-SCAN`, `(6, 22)`; `global country 00` may remain |
| T7 | Log shows `ignored` warning; `iw reg get` falls back; adapter not broken |
| T8 | Log shows `firmware rejected MCC ... falling back`; adapter not broken |
| T9 | AP starts on 149–165; client receives IP and reaches internet |
| T10 | After upgrade `dkms status` shows `installed` for new kernel; after reboot `force_mcc` and `country CN` persist |
| T11 | After removal `dkms status` has no entry; `modinfo -F filename iwlwifi` points to `kernel/` original |

---

## 5. Record of Host Verification

2026-12-29 on `7.3.9-arch1-1` + AX210: with `force_mcc=CN`, `phy#5 (self-managed)` changed from `country 00` to `country CN`, 5735–5835 MHz had no `no IR`/`PASSIVE-SCAN` and showed `(6, 22)`; `/sys/module/iwlwifi/parameters/force_mcc = CN`; `updates/dkms` version loaded; no `force_mcc`/LAR warnings. Sample output: [examples/iw-reg-get-verify.example.txt](../examples/iw-reg-get-verify.example.txt).

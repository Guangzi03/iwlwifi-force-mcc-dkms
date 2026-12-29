# Troubleshooting

[简体中文](TROUBLESHOOTING.md) | [Overview](../README.en.md)

This document provides a systematic troubleshooting matrix. For general usage see [USAGE.en.md](USAGE.en.md); for verification criteria see [TESTING.en.md](TESTING.en.md).

---

## 1. Quick Diagnostic Commands

```bash
uname -r                                        # kernel version
ls -d /usr/lib/modules/$(uname -r)/build        # matching headers present?
dkms status                                     # DKMS module status
modinfo -F filename iwlwifi iwlmvm              # loaded module origin
cat /sys/module/iwlwifi/parameters/force_mcc    # current parameter value
iw reg get                                      # regdomain
journalctl -k --no-pager -b | grep -iE 'iwlwifi|force_mcc|LAR|MCC'
sh examples/verify-force-mcc.sh                 # one-shot read-only check
```

---

## 2. Troubleshooting Matrix

| # | Symptom | Likely cause | Diagnose | Fix |
|---|---|---|---|---|
| 1 | `makepkg` reports missing `base-devel`/`dkms` | Dependencies absent | `pacman -Q base-devel dkms` | `sudo pacman -S --needed base-devel dkms` |
| 2 | DKMS build fails, kernel headers not found | `linux-headers` mismatch | `ls /usr/lib/modules/$(uname -r)/build` | Install matching `sudo pacman -S linux-headers`; upgrade headers with kernel |
| 3 | clang-built kernel reports unrecognized `-mllvm` | LLVM kernel built with GCC | `zcat /proc/config.gz \| grep CC_VERSION_TEXT` | Use `LLVM=1` + matching toolchain, or rebuild against proper source baseline (see [DEVELOPMENT.en.md](DEVELOPMENT.en.md)) |
| 4 | `force_mcc` parameter absent or empty | Config commented / driver not reloaded / old module loaded | `cat /sys/module/iwlwifi/parameters/force_mcc`, `modinfo -F filename iwlwifi` | Uncomment `options iwlwifi force_mcc=CN`; `sudo modprobe -r iwlmvm iwlwifi && sudo modprobe iwlwifi` or reboot |
| 5 | Parameter set but `iw reg get` still `country 00`, log shows `firmware rejected MCC` | Firmware rejected the MCC | `journalctl -k \| grep force_mcc` | Confirm 2-letter uppercase ISO 3166 alpha-2 code; use a firmware-supported code; soft fallback means system intact |
| 6 | Log shows `force_mcc '...' ignored: expected 2 uppercase...` | Invalid input (lowercase/wrong length/digits) | Check `/etc/modprobe.d/` | Use 2 uppercase letters like `CN`, `US`, `JP` |
| 7 | `dkms status` shows `added` instead of `installed` | Build/install did not succeed | `journalctl -k`, `/var/lib/dkms/iwlwifi-force-mcc/7.3.9/build/make.log` | Check headers/toolchain; `sudo dkms install iwlwifi-force-mcc/7.3.9` if needed |
| 8 | `modprobe` rejects unsigned module / `Operation not permitted` | Secure Boot enforcing signatures | `bootctl status`, `zcat /proc/config.gz \| grep MODULE_SIG_FORCE` | Enroll MOK (`sudo dkms generate_mok` + `mokutil --import`) or disable Secure Boot (see [SYSTEM_REQUIREMENTS.en.md](SYSTEM_REQUIREMENTS.en.md)) |
| 9 | `country CN` active but 5 GHz hotspot still fails | Hotspot on 36–48 or DFS channel | `iw phy0 channels \| grep -A2 '5745 MHz'`, hotspot config | Use channels 149/153/157/161/165; `band a`; avoid DFS |
| 10 | `pacman -Qkk linux` reports 2 altered files | Standard DKMS override of in-tree modules | `pacman -Qkk linux` | Safe to ignore; self-heals on kernel upgrade (see [SYSTEM_REQUIREMENTS.en.md](SYSTEM_REQUIREMENTS.en.md)) |
| 11 | `dkms status` warns `iwldvm`/`iwlmld` already installed | Unaffected modules skipped | `dkms status` | Harmless; `CONFIG_MODVERSIONS` unset on this host, AX210 uses `iwlmvm` |
| 12 | 5 GHz stops working after kernel upgrade | New kernel not rebuilt / headers missing / no reboot | `dkms status`, `uname -r`, `modinfo -F filename iwlwifi` | Install new headers, `sudo dkms autoinstall`, reboot; confirm `updates/dkms` version loaded |
| 13 | `global country 00` still present in `iw reg get` | Normal behaviour | `iw reg get` | `self-managed` wiphy uses its own regd; only `phy#N` needs to be CN |
| 14 | Leftover config after removal | `backup` file kept as `.pacsave` | `ls /etc/modprobe.d/iwlwifi-force-mcc*` | Delete `.pacsave` if desired; `sudo modprobe -r iwlmvm iwlwifi && sudo modprobe iwlwifi` |

---

## 3. Kernel Log Warning Meanings

| Log message | Meaning | Action needed |
|---|---|---|
| `force_mcc 'CN' ignored: expected 2 uppercase ISO 3166 alpha-2 letters` | Invalid parameter format, ignored, default LAR used | Yes: fix parameter |
| `force_mcc 'CN': firmware rejected MCC, falling back to default LAR` | Firmware rejected MCC; soft fallback | Yes: verify country code supported by firmware |
| `force_mcc 'CN': failed to set regdomain (%d), falling back to default LAR` | cfg80211 regdomain set failed; soft fallback | Depends: inspect error code & kernel log |
| No `force_mcc` warning and `phy#N` is `country CN` | Success path | No |

---

## 4. Still Unresolved?

1. Run `sh examples/verify-force-mcc.sh` to collect full status;
2. Attach `uname -r`, `dkms status`, `iw reg get`, relevant `journalctl -k`, and adapter model (`lspci -nn | grep -i network`) when filing an issue;
3. Cross-check [TESTING.en.md](TESTING.en.md) to confirm all verification criteria are met.

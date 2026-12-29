# Examples Directory

[简体中文](README.md) | [Overview](../README.en.md)

This directory provides reference/template configs, a verification script, and a sample output. All items are read-only or templates and do not alter critical system state (`verify-force-mcc.sh` is entirely read-only).

---

## Files

| File | Purpose |
|---|---|
| [`iwlwifi-force-mcc.conf.example`](iwlwifi-force-mcc.conf.example) | Multi-region template for `/etc/modprobe.d/iwlwifi-force-mcc.conf` (CN/US/JP/DE examples, all commented) |
| [`verify-force-mcc.sh`](verify-force-mcc.sh) | One-shot read-only verification: kernel/headers, DKMS status, module origin, `force_mcc` parameter, regdomain |
| [`iw-reg-get-verify.example.txt`](iw-reg-get-verify.example.txt) | Real `iw reg get` output from this host with `force_mcc=CN`, plus success indicators |

---

## Usage Examples

### 1. Configure a country code

```bash
sudo cp examples/iwlwifi-force-mcc.conf.example /etc/modprobe.d/iwlwifi-force-mcc.conf
sudo nano /etc/modprobe.d/iwlwifi-force-mcc.conf    # uncomment your region's line
sudo modprobe -r iwlmvm iwlwifi
sudo modprobe iwlwifi
```

### 2. One-shot verification

```bash
sh examples/verify-force-mcc.sh
```

Read-only, no root needed; prints `[OK]` / `[INFO]` per check. Full pass criteria: [docs/TESTING.en.md](../docs/TESTING.en.md).

### 3. Compare verification output

```bash
iw reg get
```

Compare with [`iw-reg-get-verify.example.txt`](iw-reg-get-verify.example.txt): the target wiphy should show `country CN`, and 5735–5835 MHz (149–165) should have no `no IR`/`PASSIVE-SCAN`.

> **Regulatory notice**: `force_mcc` does not bypass legal transmit limits. Set only your own country/region code and use authorized channels (149–165 for CN).

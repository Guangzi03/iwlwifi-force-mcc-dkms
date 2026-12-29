# 测试方案、复现步骤与验证标准

[English](TESTING.en.md) | [返回总览](../README.md)

本文档定义本包的测试方案、复现步骤与逐项验证标准，供维护者与用户在构建后、升级后或排障时核对。开发流程见 [DEVELOPMENT.md](DEVELOPMENT.md)，排障见 [TROUBLESHOOTING.md](TROUBLESHOOTING.md)。

---

## 1. 测试环境

- Arch Linux `x86_64`，内核 `7.3.9-arch1-1`（GCC 构建），`linux-headers 7.3.9.arch1-1`；
- Intel AX210（`iwlwifi` + `iwlmvm`），固件支持 LAR 与 `MCC_UPDATE_CMD`；
- `base-devel`、`dkms` 已安装；SecureBoot=0、`CONFIG_MODVERSIONS`/`CONFIG_MODULE_SIG_FORCE` 未启用。

---

## 2. 测试矩阵

| ID | 测试项 | 类型 | 目标 |
|---|---|---|---|
| T1 | 源码与补丁编译验证 | 构建 | `iwl-drv.o`、`mvm/nvm.o` 零错误零警告 |
| T2 | 打包洁净性与校验和 | 构建 | 包内无 `.cmd`/`.o`/`.ko`/`.mod`，无 `/usr/local`，`sha256sums` 一致 |
| T3 | 安装与 DKMS 状态 | 安装 | `pacman -U` 成功，`dkms status` 为 `installed` |
| T4 | 模块参数暴露 | 功能 | `modinfo` 与 `/sys/module/iwlwifi/parameters/force_mcc` 可见 |
| T5 | 默认行为（不启用） | 功能 | 未设参数时与上游一致，零侵入 |
| T6 | 强制国家码生效 | 功能 | `force_mcc=CN` → `phy#N` 为 `country CN`，149–165 无 `no IR` |
| T7 | 软降级：非法输入 | 稳健性 | 小写/超长输入 `IWL_WARN` 且忽略，设备正常 |
| T8 | 软降级：固件拒绝 | 稳健性 | 拒绝时 `IWL_WARN` 并回退默认 LAR，设备可用 |
| T9 | 5 GHz 热点实测 | 端到端 | 149–165 信道 AP 启动成功，客户端可连接上网 |
| T10 | 内核升级自动重编 | 维护 | 升级后自动 `installed`，重启后参数仍生效 |
| T11 | 卸载与恢复 | 维护 | `pacman -Rns` 后内核原驱动恢复 |

---

## 3. 复现步骤

### 3.1 构建与安装（T1–T3）

```bash
cd iwlwifi-force-mcc-dkms
makepkg -f --clean
tar --zstd -tvf iwlwifi-force-mcc-dkms-*.pkg.tar.zst | grep -E '\.(cmd|o|ko|mod)$' || echo "T2 clean"
sudo pacman -U --noconfirm iwlwifi-force-mcc-dkms-*.pkg.tar.zst
dkms status                                     # T3: 应为 installed
```

### 3.2 功能与稳健性（T4–T8）

```bash
modinfo -F parm iwlwifi | grep force_mcc         # T4
sh examples/verify-force-mcc.sh                 # 综合只读校验

# T5 默认不启用：/etc/modprobe.d/iwlwifi-force-mcc.conf 中 force_mcc 为注释
# T6 启用 CN：
sudo sed -i 's/^# options iwlwifi force_mcc=CN/options iwlwifi force_mcc=CN/' \
  /etc/modprobe.d/iwlwifi-force-mcc.conf
sudo modprobe -r iwlmvm iwlwifi && sudo modprobe iwlwifi
iw reg get                                      # phy#N 应为 country CN

# T7 非法输入（测试后恢复为 CN）：
sudo sed -i 's/force_mcc=CN/force_mcc=cn/' /etc/modprobe.d/iwlwifi-force-mcc.conf
sudo modprobe -r iwlmvm iwlwifi && sudo modprobe iwlwifi
journalctl -k --no-pager -b | grep force_mcc    # 应见 ignored 告警
```

> T8（固件拒绝）依赖特定固件/国家码组合，属于条件测试；若日志出现 `firmware rejected MCC` 且网卡仍可用即通过。

### 3.3 端到端热点（T9）

```bash
nmcli device wifi hotspot ifname <无线接口> con-name Hotspot5G \
  ssid My5G password 'yourpassword' band a channel 149
# 客户端应能连接并上网；信道选 149–165
```

### 3.4 维护（T10–T11）

```bash
sudo pacman -Syu                                # T10：同步升级 linux 与 linux-headers
dkms status                                     # 新内核应 installed
sudo reboot
sh examples/verify-force-mcc.sh

sudo pacman -Rns iwlwifi-force-mcc-dkms         # T11
sudo modprobe -r iwlmvm iwlwifi && sudo modprobe iwlwifi
modinfo -F filename iwlwifi                     # 应回到 kernel/... 原版
```

---

## 4. 验证标准（通过判定）

| ID | 通过标准 |
|---|---|
| T1 | `make` 目标编译返回 0，无 error/warning |
| T2 | 包内无编译残留、无 `/usr/local`；4 个 source 的 sha256 与 `PKGBUILD` 一致 |
| T3 | `pacman -U` 成功；`dkms status` 含 `iwlwifi-force-mcc/7.3.9, <kver>, x86_64: installed` |
| T4 | `modinfo -F parm iwlwifi` 显示 `force_mcc:... (charp)`；`/sys/module/iwlwifi/parameters/force_mcc` 可读 |
| T5 | 参数为空时 `iw reg get` 与未打补丁上游一致（LAR 自主行为） |
| T6 | 目标 wiphy 为 `country CN`；5735–5835 MHz（149–165）无 `no IR`/`PASSIVE-SCAN`，有 `(6, 22)`；`global country 00` 可保留 |
| T7 | 日志见 `ignored` 告警；`iw reg get` 回退默认；网卡未失效 |
| T8 | 日志见 `firmware rejected MCC ... falling back`；网卡未失效 |
| T9 | AP 在 149–165 启动成功，客户端获取 IP 并可上网 |
| T10 | 升级后 `dkms status` 新内核为 `installed`，重启后 `force_mcc` 与 `country CN` 仍生效 |
| T11 | 卸载后 `dkms status` 无该条目，`modinfo -F filename iwlwifi` 指向 `kernel/` 原版 |

---

## 5. 本机已通过的实测记录

2026-12-29 于 `7.3.9-arch1-1` + AX210：`force_mcc=CN` 后 `phy#5 (self-managed)` 从 `country 00` 变为 `country CN`，5735–5835 MHz 无 `no IR`/`PASSIVE-SCAN` 且有 `(6, 22)`；`/sys/module/iwlwifi/parameters/force_mcc = CN`；已加载 `updates/dkms` 版本；无 `force_mcc`/LAR 告警。样例输出见 [examples/iw-reg-get-verify.example.txt](../examples/iw-reg-get-verify.example.txt)。

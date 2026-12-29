# 使用说明：拉取、编译、安装与后续维护

[English](USAGE.en.md) | [返回总览](../README.md)

本文档面向首次接触本仓库的用户，确保能够顺利拉取、编译、安装并长期维护。

---

## 1. 前置条件

| 依赖 | 说明 |
|---|---|
| Arch Linux（`x86_64`） | 本包针对 Arch 官方内核构建 |
| `base-devel` | 提供 `make`、`patch`、`gcc` 等构建工具：`sudo pacman -S base-devel` |
| `dkms` | 提供 DKMS 工具与 pacman hook：`sudo pacman -S dkms` |
| `linux-headers` | **必须与当前运行内核匹配**：`sudo pacman -S linux-headers`。DKMS 用其编译模块；每升级一次 `linux` 都要确保对应 `linux-headers` 已安装 |
| 受支持的 Intel 网卡 | 如 AX210（`iwlwifi` + `iwlmvm`），且固件支持 LAR |

确认当前内核与头文件匹配：

```bash
uname -r
ls -d /usr/lib/modules/$(uname -r)/build    # 应存在
```

> **Secure Boot**：本机 `SecureBoot=0`、内核 `CONFIG_MODULE_SIG_FORCE is not set`，DKMS 模块可直接加载。若您的机器启用了 Secure Boot 且强制签名，需为 DKMS 生成并注册 MOK（首次 `dkms build` 会自动提示，或手动 `sudo dkms generate_mok` 后按 `mokutil --import` 流程在重启时注册）。否则未签名模块会被内核拒绝加载。

---

## 2. 拉取仓库

```bash
git clone <仓库地址> iwlwifi-force-mcc-dkms
cd iwlwifi-force-mcc-dkms
```

仓库自带源码 tarball 与补丁，**无需联网下载内核源码**即可构建。

---

## 3. 编译与安装

以**普通用户**运行 `makepkg`（切勿 root 运行）：

```bash
makepkg -si
```

- `-s`：自动检查/安装缺失依赖（会调用 `sudo` 安装 `dkms` 等）；
- `-i`：构建成功后调用 `pacman -U` 安装（会提权输入密码）。

或分步执行便于检查：

```bash
makepkg -f                                  # 仅构建，产出 .pkg.tar.zst
pacman -Qlp iwlwifi-force-mcc-dkms-7.3.9-1-x86_64.pkg.tar.zst   # 查看包内文件
sudo pacman -U --noconfirm iwlwifi-force-mcc-dkms-7.3.9-1-x86_64.pkg.tar.zst
```

安装过程中 `dkms` 的 pacman hook 会自动执行 `add → build → install → depmod`，并触发 initramfs 重建，通常耗时数十秒。

---

## 4. 启用国家代码

默认**不启用**（`/etc/modprobe.d/iwlwifi-force-mcc.conf` 中 `options iwlwifi force_mcc=CN` 为注释），以保持上游行为并遵守无线电法规。

按您所在国家或地区填写 ISO 3166 alpha-2 **两位大写**代码，例如中国大陆为 `CN`：

```bash
sudo nano /etc/modprobe.d/iwlwifi-force-mcc.conf
# 取消注释并按需修改：
# options iwlwifi force_mcc=CN
```

参数是只读的（`0444`），仅在模块加载时生效，因此需重载驱动或重启：

```bash
sudo modprobe -r iwlmvm iwlwifi
sudo modprobe iwlwifi
```

如果模块正在被占用无法卸载，重启最稳妥：

```bash
sudo reboot
```

---

## 5. 验证

参数是否生效：

```bash
cat /sys/module/iwlwifi/parameters/force_mcc     # 应输出 CN
modinfo -F parm iwlwifi | grep force_mcc
```

监管域是否切换：

```bash
iw reg get
```

成功后应看到类似（wiphy 编号因机器而异）：

```
phy#5 (self-managed)
country CN: DFS-UNSET
    ...
    (5735 - 5755 @ 80), (6, 22), (N/A), AUTO-BW, ...
    ...
```

关键点：
- 目标 wiphy 从 `country 00` 变为 `country CN`；
- 5735–5835 MHz（信道 149–165）带 `(6, 22)` 发射功率、无 `no IR` / `PASSIVE-SCAN`；
- `global country 00` 保持不变属**正常**：`self-managed` wiphy 以自身 regd 为准。

DKMS 与模块来源：

```bash
dkms status
modinfo -F filename iwlwifi iwlmvm             # 应指向 /lib/modules/<kver>/updates/dkms/
```

内核日志有无告警：

```bash
journalctl -k --no-pager -b | grep -iE 'force_mcc|iwlwifi.*(country|regdomain|LAR|MCC)'
```

---

## 6. 开启 5 GHz 热点

以 CN 为例，5150–5250 MHz（信道 36–48）为被动扫描/室内受限，**请选择 149 / 153 / 157 / 161 / 165 信道**创建 5 GHz AP（20 MHz 或面板支持的 40 MHz 组合）。

若使用 NetworkManager：

```bash
nmcli device wifi hotspot ifname wlp3s0 con-name Hotspot5G \
  ssid My5G password 'yourpassword' band a channel 149
```

若热点面板仍激活失败，检查是否固定到了 36–48 或 DFS 信道，改用 149–165 后再试。

---

## 7. 内核升级后的行为

执行 `sudo pacman -Syu` 升级 `linux` 与 `linux-headers` 时：

1. `70-dkms-upgrade.hook` 在事务前移除旧内核的 DKMS 模块；
2. `70-dkms-install.hook` 在事务后对新内核自动 `add → build → install → depmod`；
3. `options iwlwifi force_mcc=CN` 因 `backup` 声明得以保留。

**无需任何手动操作**；重启进入新内核后模块自动生效。可用 `dkms status` 确认新内核条目为 `installed`。

注意事项：
- 必须同步安装新内核对应的 `linux-headers`，否则 DKMS 构建失败（`dkms status` 可能显示 `added` 而非 `installed`）；
- 若未来内核的 iwlwifi 内部 API 发生破坏性变更导致补丁不再适用，需要更新源码 tarball 与 `force-mcc.patch` 并递增 `pkgver`/`pkgrel` 后重新打包。

---

## 8. 卸载与恢复

```bash
sudo pacman -Rns iwlwifi-force-mcc-dkms
sudo modprobe -r iwlmvm iwlwifi
sudo modprobe iwlwifi                        # 或 sudo reboot
```

卸载时 `71-dkms-remove.hook` 会移除 DKMS 模块，`depmod` 后内核原有的 `iwlwifi` / `iwlmvm` 恢复生效。`/etc/modprobe.d/iwlwifi-force-mcc.conf` 因声明为 `backup`，卸载时可能保留为 `.pacsave`，可按需删除。

---

## 9. 故障排查

| 现象 | 原因 / 处理 |
|---|---|
| `makepkg` 报 `linux-headers not found` 或 DKMS 构建失败 | 安装与 `uname -r` 匹配的 `linux-headers` |
| `force_mcc` 参数不生效，`/sys/module/iwlwifi/parameters/force_mcc` 为空 | 未取消注释、或加载模块后未重载/重启；确认 `AUTOINSTALL` 后 `sudo modprobe -r iwlmvm iwlwifi && sudo modprobe iwlwifi` |
| `iw reg get` 仍 `country 00` | 内核日志查 `force_mcc` 告警：若提示 `firmware rejected MCC` 表示固件拒绝该国家码（软降级，未破坏系统）；确认国家码为 2 位大写 |
| `modprobe` 报签名拒绝（Secure Boot） | 注册 DKMS 的 MOK，或关闭 Secure Boot |
| `pacman -Qkk linux` 报 2 altered files | DKMS 覆盖同名模块的标准现象，可忽略；内核升级后自愈 |
| `dkms status` 显示 `iwldvm`/`iwlmld` already installed 警告 | 未受补丁影响的模块被跳过，无害（详见 [ARCH_COMPLIANCE.md](ARCH_COMPLIANCE.md)） |
| 5 GHz 热点仍失败但 `country CN` 已生效 | 热点选到了 36–48 或 DFS 信道；改选 149–165 |

---

## 10. 合规声明

`force_mcc` 仅用于使固件监管域与您所在地区一致，**不会绕过法定发射限制**。请仅使用当地法规授权的信道与功率，并自行承担合规责任。

---

## 11. 延伸阅读

- 安装指南：[INSTALL.md](../INSTALL.md)
- 系统化故障排查：[TROUBLESHOOTING.md](TROUBLESHOOTING.md)
- 测试方案与验证标准：[TESTING.md](TESTING.md)
- 系统环境要求与 ABI 风险：[SYSTEM_REQUIREMENTS.md](SYSTEM_REQUIREMENTS.md)
- 开发维护：[DEVELOPMENT.md](DEVELOPMENT.md)
- 示例配置与校验脚本：[examples/README.md](../examples/README.md)

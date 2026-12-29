# 故障排查

[English](TROUBLESHOOTING.en.md) | [返回总览](../README.md)

本文档提供系统化的故障排查矩阵。通用使用流程见 [USAGE.md](USAGE.md)，测试标准见 [TESTING.md](TESTING.md)。

---

## 1. 快速诊断命令集

```bash
uname -r                                        # 内核版本
ls -d /usr/lib/modules/$(uname -r)/build        # headers 是否匹配
dkms status                                     # DKMS 模块状态
modinfo -F filename iwlwifi iwlmvm              # 加载的模块来源
cat /sys/module/iwlwifi/parameters/force_mcc    # 参数当前值（可能报不存在=未加载 Parameters）
iw reg get                                      # 监管域
journalctl -k --no-pager -b | grep -iE 'iwlwifi|force_mcc|LAR|MCC'
sh examples/verify-force-mcc.sh                 # 一键只读校验
```

---

## 2. 故障排查矩阵

| # | 现象 | 可能原因 | 诊断 | 处理 |
|---|---|---|---|---|
| 1 | `makepkg` 报缺少 `base-devel`/`dkms` | 依赖未装 | `pacman -Q base-devel dkms` | `sudo pacman -S --needed base-devel dkms` |
| 2 | DKMS 构建失败，报找不到内核头文件 | `linux-headers` 与内核不匹配 | `ls /usr/lib/modules/$(uname -r)/build` | 安装匹配版本 `sudo pacman -S linux-headers`；升级内核后同步升级 headers |
| 3 | clang 构建内核报 `-mllvm` 无法识别 | 内核为 LLVM 构建但用 GCC 编模块 | `zcat /proc/config.gz \| grep CC_VERSION_TEXT` | 使用 `LLVM=1` 及匹配工具链，或改用对应内核源码基线重建（见 [DEVELOPMENT.md](DEVELOPMENT.md)） |
| 4 | `force_mcc` 参数不存在或为空 | 配置未取消注释 / 未重载驱动 / 加载了旧模块 | `cat /sys/module/iwlwifi/parameters/force_mcc`、`modinfo -F filename iwlwifi` | 取消注释 `options iwlwifi force_mcc=CN`；`sudo modprobe -r iwlmvm iwlwifi && sudo modprobe iwlwifi` 或重启 |
| 5 | 参数已设但 `iw reg get` 仍 `country 00`，日志出现 `firmware rejected MCC` | 固件拒绝该国家码 | `journalctl -k \| grep force_mcc` | 确认 2 位大写 ISO 3166 alpha-2 代码；换用固件支持的代码；属软降级，系统未损坏 |
| 6 | 日志出现 `force_mcc '...' ignored: expected 2 uppercase...` | 输入非法（小写/长度不符/含数字） | 查看 `/etc/modprobe.d/` | 改为 2 位大写如 `CN`、`US`、`JP` |
| 7 | `dkms status` 显示 `added` 而非 `installed` | 构建未成功或未安装 | `journalctl -k`、`/var/lib/dkms/iwlwifi-force-mcc/7.3.9/build/make.log` | 检查 headers 与工具链；必要时 `sudo dkms install iwlwifi-force-mcc/7.3.9` |
| 8 | `modprobe` 报签名拒绝 / `Operation not permitted` | Secure Boot 强制签名 | `bootctl status`、`zcat /proc/config.gz \| grep MODULE_SIG_FORCE` | 注册 MOK（`sudo dkms generate_mok` + `mokutil --import`）或关闭 Secure Boot（见 [SYSTEM_REQUIREMENTS.md](SYSTEM_REQUIREMENTS.md)） |
| 9 | `country CN` 已生效但 5 GHz 热点仍失败 | 热点选到 36–48 或 DFS 信道 | `iw phy0 channels \| grep -A2 '5745 MHz'`、热点配置 | 改用 149/153/157/161/165 信道；`band a`；避开 DFS |
| 10 | `pacman -Qkk linux` 报 2 altered files | DKMS 覆盖内核同名模块的标准现象 | `pacman -Qkk linux` | 可忽略；内核升级后自愈（见 [SYSTEM_REQUIREMENTS.md](SYSTEM_REQUIREMENTS.md)） |
| 11 | `dkms status` 提示 `iwldvm`/`iwlmld` already installed | 未受补丁影响的模块被跳过覆盖 | `dkms status` | 无害；本机 `CONFIG_MODVERSIONS` 未启用、AX210 用 `iwlmvm` |
| 12 | 内核升级后 5 GHz 又失效 | 新内核模块未重编 / 未装新 headers / 未重启 | `dkms status`、`uname -r`、`modinfo -F filename iwlwifi` | 装新 headers，`sudo dkms autoinstall`，重启；确认加载 `updates/dkms` 版本 |
| 13 | `iw reg get` 中 `global country 00` 仍存在 | 正常现象 | `iw reg get` | `self-managed` wiphy 以自身 regd 为准，只需 `phy#N` 为 CN |
| 14 | 卸载后仍有残留配置 | `backup` 文件保留为 `.pacsave` | `ls /etc/modprobe.d/iwlwifi-force-mcc*` | 按需删除 `.pacsave`，或 `sudo modprobe -r iwlmvm iwlwifi && sudo modprobe iwlwifi` |

---

## 3. 内核日志告警含义

| 日志 | 含义 | 是否需处理 |
|---|---|---|
| `force_mcc 'CN' ignored: expected 2 uppercase ISO 3166 alpha-2 letters` | 参数格式非法，已忽略并回退默认 LAR | 是：修正参数 |
| `force_mcc 'CN': firmware rejected MCC, falling back to default LAR` | 固件拒绝 MCC，已软降级 | 是：核实国家码是否被固件支持 |
| `force_mcc 'CN': failed to set regdomain (%d), falling back to default LAR` | cfg80211 设置 regdomain 失败，已软降级 | 视情况：查看错误码与内核日志 |
| 无 `force_mcc` 告警且 `phy#N` 为 `country CN` | 成功路径 | 否 |

---

## 4. 仍未解决时

1. 运行 `sh examples/verify-force-mcc.sh` 收集完整状态；
2. 附上 `uname -r`、`dkms status`、`iw reg get`、相关 `journalctl -k` 与网卡型号（`lspci -nn | grep -i network`）提交 issue；
3. 对照 [TESTING.md](TESTING.md) 确认是否满足全部验证标准。

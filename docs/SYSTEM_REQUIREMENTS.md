# 系统环境要求与 ABI 风险评估

[English](SYSTEM_REQUIREMENTS.en.md) | [返回总览](../README.md)

本文档说明运行、构建本包所需的系统环境，并系统评估 ABI、内核兼容性与 Secure Boot 等风险。

---

## 1. 运行环境要求

| 项目 | 要求 | 说明 |
|---|---|---|
| 发行版 | Arch Linux（`x86_64`） | 打包规范与 hook 针对 Arch；其它 Arch 衍生版（如 CachyOS）需按其内核工具链调整 |
| 内核 | 源码基线 `7.3.9-arch1`；运行内核建议同版本或兼容版本 | DKMS 针对当前内核重编；内核内部 API 变动时需更新源码基线 |
| `linux-headers` | 必须与运行内核精确匹配 | DKMS 编译依赖 `/usr/lib/modules/$(uname -r)/build` |
| 构建工具 | `base-devel`（`make`、`patch`、`gcc`、`sed` 等） | `makepkg` 需要 |
| DKMS | `dkms`（提供工具与 pacman hook） | `PKGBUILD` 唯一显式 `depends` |
| 无线网卡 | Intel `iwlwifi` 支持、LAR 机制（如 AX200/AX201/AX203/AX210） | 无 LAR 的固件直接走上游路径，参数不生效但无害 |
| 固件 | 支持 `MCC_UPDATE_CMD` 且支持目标国家 MCC | 固件拒绝时软降级 |
| 权限 | 构建以普通用户，安装/模块重载需 root（sudo） | `makepkg` 禁止 root 运行 |
| Secure Boot | 若 `CONFIG_MODULE_SIG_FORCE=y` 或 kernel lockdown，需 MOK 签名 | 详见 §4 |

---

## 2. 编译器与内核构建方式匹配

- 本机内核 `7.3.9-arch1-1` 为 **GCC 构建**（`vermagic` 为 `... SMP preempt mod_unload`），DKMS 默认 `make` 使用 GCC，匹配。
- 若目标内核由 **clang/LLVM 构建**（如 CachyOS、部分自定义内核），编译模块时需 `LLVM=1` 且使用匹配工具链，否则会出现 `-mllvm` 等参数错误或 vermagic 不匹配。可通过 `/proc/config.gz` 中 `CONFIG_CC_VERSION_TEXT` 或 `modinfo` 的 vermagic 判断。

---

## 3. ABI 与内核兼容性风险

### 3.1 本次补丁的 ABI 影响

- `char *force_mcc;` 新增于 `struct iwl_mod_params` **末尾**，所有既有字段偏移不变。
- `iwlwifi_mod_params` 是由 `iwlwifi.ko` 通过 `IWL_EXPORT_SYMBOL` 导出的共享符号，被 `dvm/`（9）、`mvm/`（11）、`mld/`（6）等文件引用。
- DKMS 安装时仅覆盖二进制发生变化的 `iwlwifi`、`iwlmvm`；未变化的 `iwldvm`、`iwlmld` 被跳过（报 `already installed (unversioned module)`）。

**风险评估**：

| 条件 | 本机状态 | 影响 |
|---|---|---|
| `CONFIG_MODVERSIONS`（导出符号 CRC 校验） | `# CONFIG_MODVERSIONS is not set` | 无 CRC 不匹配拒绝加载问题 |
| `force_mcc` 字段位置 | 结构体末尾 | 既有字段偏移不变，stock `iwldvm`/`iwlmld` 访问兼容 |
| 网卡实际使用的 opmode | AX210 使用 `iwlmvm`（已覆盖） | 不加载 `iwldvm`/`iwlmld` |
| `CONFIG_MODULE_SIG_FORCE` | 未设置 | DKMS 未签名模块可加载 |

结论：**当前环境下无实际 ABI 风险**。若未来内核启用 `CONFIG_MODVERSIONS` 且导出符号 CRC 随结构体变化，则应同步重编全部 4 个模块（见 [ARCH_COMPLIANCE.md](ARCH_COMPLIANCE.md) 已知边界）。

### 3.2 内核升级与源码基线

- `pkgver=7.3.9` 与 `v7.3.9-arch1` 源码对应；DKMS 会针对新内核 **用同一份源码** 重编。
- 只要内核 `iwlwifi` 子系统内部 API 保持兼容，重编即可成功；若上游发生破坏性 API 变更，补丁可能不再适用，需更新源码 tarball 与 `force-mcc.patch` 并递增 `pkgver`/`pkgrel`。
- 这是所有源码级 DKMS 包的共同边界，非本包缺陷。

### 3.3 `pacman -Qkk linux` 的 2 个 altered files

DKMS 将 `iwlwifi.ko.zst`、`iwlmvm.ko.zst` 安装到 `/lib/modules/<kver>/updates/dkms/` 时会迁移内核树中的同名文件，导致 `pacman -Qkk linux` 报告 2 altered files。这是 DKMS 覆盖同名内核模块的标准行为；内核升级时 `linux` 包恢复原文件、dkms hook 重新覆盖，可自愈。

---

## 4. Secure Boot 要求

- 本机 `SecureBoot=0`、`CONFIG_MODULE_SIG_FORCE is not set`，无需 MOK 签名。
- 在启用 Secure Boot 且强制签名校验的机器上，未签名 DKMS 模块会被拒绝加载。可选：
  1. 生成并注册 MOK：`sudo dkms generate_mok`，再按 `mokutil --import` 流程在重启时注册；
  2. 或关闭 Secure Boot（降低安全性，不推荐）。
- 依据 ArchWiki：内核处于 lockdown / 强制签名模式时，DKMS 模块加载失败属预期安全行为。

---

## 5. 监管域与合规环境

- `force_mcc` 只把固件监管域对齐到用户指定国家，**不绕过法定发射限制**。
- CN 示例：5150–5250 MHz（信道 36–48）为 `PASSIVE-SCAN`/`NO-OUTDOOR`，5 GHz AP 应使用 149–165 信道。
- 6 GHz 不在本方案范围内。用户须自行确认所在地区允许的国家码与信道。

---

## 6. 兼容性矩阵（本机已验证 + 参考验证）

| 环境 | 网卡 | 内核 | 构建方式 | 状态 |
|---|---|---|---|---|
| 本机 Arch | Intel AX210 | `7.3.9-arch1-1` | GCC | ✅ 已验证：`force_mcc=CN`，149–165 可发 AP |
| 参考项目（tianqi） | Intel AX203 | `7.2.8-2-cachyos` | clang/LLVM（`LLVM=1`） | ✅ 参考文章验证：149/80MHz AP |

其它 Intel AX 系列与内核版本在 API 兼容的前提下理论上同理，欢迎反馈测试结果（测试标准见 [TESTING.md](TESTING.md)）。

# 功能说明、原理与稳健性设计

[English](ARCHITECTURE.en.md) | [返回总览](../README.md)

本文档阐述 `iwlwifi-force-mcc-dkms` 的功能、Intel LAR 问题的底层原理、补丁的逐文件逻辑处理流程、版本特色与稳健性优化，以及编码规范遵守情况。

---

## 1. 问题根因：Intel LAR 与 `no IR`

### 1.1 什么是 LAR

Intel 无线固件实现了 **LAR（Location-Aware Regulatory，位置感知监管）**：固件根据扫描到的 AP 信标、BIOS/平台提供的 MCC（Mobile Country Code）等信息，自主推断设备所处监管域，并据此决定各信道的发射功率与是否允许主动辐射。开启 LAR 时，`iw reg get` 中对应的 wiphy 显示为 `(self-managed)`，即监管域由固件自行管理，内核 cfg80211 的 `iw reg set` 对其无效。

### 1.2 为什么会失败

当固件既无法通过 BIOS 获得 MCC、也无法从环境推断出可靠国家码时，LAR 会停留在：

```
phy#0 (self-managed)
country 00: DFS-UNSET
```

`country 00` 是"未设定"的世界域。在此状态下，5 GHz 信道全部带有 `no IR`（No Initiate Radiation）：允许被动监听与作为 STA 关联，但**禁止主动发起辐射**。作为 AP 建热点需要主动发送 beacon 与探测响应，因此必然失败，热点面板提示"激活失败"。

已排除的可能原因：固件过旧、内核过旧、`rfkill` 硬/软阻塞、NetworkManager unmanaged、AP 模式不支持。实测免编译方案（`nmcli device wifi rescan` 主动扫描 5 GHz 网络以触发 LAR 学习）亦无效，扫描后 `iw reg get` 仍为 `country 00`。

### 1.3 为什么不能直接禁用 LAR 或 `iw reg set`

- `iw reg set CN` 对 `self-managed` wiphy 无效，内核监管提示不会改变固件持有的 MCC。
- 在新版固件上强行禁用 LAR 可能导致固件异常/崩溃，风险不可控。

因此正确思路是**顺着 LAR 机制，主动告诉固件正确的国家码**，让固件自己把监管域切到目标国家。

---

## 2. 解决方案：`force_mcc` 模块参数

### 2.1 设计思想

参考 [知乎方案](https://zhuanlan.zhihu.com/p/2089421246383577044)，在 `iwl_mvm_init_mcc()`（驱动初始化时负责与固件同步 MCC/LAR 监管域的函数）中，若用户通过模块参数 `force_mcc` 指定了国家码，则调用 `iwl_mvm_get_regdomain(..., MCC_SOURCE_BIOS, ...)` 向固件发送 `MCC_UPDATE_CMD`，主动提供该国家的 MCC。固件据此解析出对应的 regdomain 并回应，驱动再将其安装到 wiphy 上。

关键区别：**不禁用 LAR**，而是给 LAR 一个权威的初始输入。这样既解锁了目标国家的 5 GHz AP 信道，又避免了禁用 LAR 带来的固件稳定性风险。

### 2.2 逐文件改动

补丁 `force-mcc.patch` 修改 3 个源码文件（均位于 `drivers/net/wireless/intel/iwlwifi/`）：

#### (1) `iwl-modparams.h` — 共享参数结构体

`struct iwl_mod_params` 由 `iwlwifi`、`iwldvm`、`iwlmvm` 共享。新增 Doxygen 注释的字段：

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

字段置于结构体末尾，保持既有字段偏移不变（对 ABI 友好，见 §5）。

#### (2) `iwl-drv.c` — 模块参数定义

```c
module_param_named(force_mcc, iwlwifi_mod_params.force_mcc, charp, 0444);
MODULE_PARM_DESC(force_mcc,
		 "Force firmware LAR country code (2 uppercase ISO 3166 alpha-2 letters, e.g. CN); empty keeps default");
```

- 类型 `charp`（字符串指针），权限 `0444`（只读，运行时不可改，仅加载时指定）。
- 默认值为 `NULL`/空串，即默认不启用，保持上游行为。

#### (3) `mvm/nvm.c` — 核心逻辑

可调参数全部集中为宏，置于本文件以符合头文件内聚性：

```c
#define IWLWIFI_FORCE_MCC_CODE_LENGTH	2
#define IWLWIFI_FORCE_MCC_SOURCE	MCC_SOURCE_BIOS
#define IWLWIFI_FORCE_MCC_IS_UPPER_LETTER(character) \
	((character) >= 'A' && (character) <= 'Z')
```

- `IWLWIFI_FORCE_MCC_CODE_LENGTH`：ISO 3166 alpha-2 码长（2），规则可调。
- `IWLWIFI_FORCE_MCC_SOURCE`：上报给固件的 MCC 来源（`MCC_SOURCE_BIOS`，视为权威平台提示），来源可调。
- `IWLWIFI_FORCE_MCC_IS_UPPER_LETTER`：严格大写字母判定，避免 `isalpha()` 接受小写带来的区域差异与歧义。

新增模块化辅助函数 `static void iwl_mvm_apply_forced_mcc(struct iwl_mvm *mvm)`，在 `iwl_mvm_init_mcc()` 中 `if (!iwl_mvm_is_lar_supported(mvm)) return 0;` 之后调用：

```c
/* Operator-forced MCC takes precedence over LAR auto-detection. */
iwl_mvm_apply_forced_mcc(mvm);
```

---

## 3. 逻辑处理流程

```
iwl_mvm_init_mcc(mvm)                        [mvm/nvm.c]
│  前置：已持有 mvm->mutex（lockdep_assert_held 于被调函数）
│  （TLV/NVM LAR 能力冲突仅打印 Info，不阻断）
├─ if (!iwl_mvm_is_lar_supported(mvm)) return 0
│
└─ iwl_mvm_apply_forced_mcc(mvm)             [新增]
   ├─ forced_country_code = iwlwifi_mod_params.force_mcc
   ├─ 空/NULL ─────────────────────────────► return（保持上游）
   ├─ strlen != 2 || 非全大写 A-Z ─────────► IWL_WARN + return（软降级）
   ├─ mvm->lar_regdom_set = false            （ firmware 未设 LAR 时禁止扫描）
   ├─ regulatory_domain = iwl_mvm_get_regdomain(
   │        wiphy, forced_country_code, IWLWIFI_FORCE_MCC_SOURCE, NULL)
   │    └─ iwl_mvm_update_mcc() → MCC_UPDATE_CMD → 固件回应
   │    ├─ 成功：lar_regdom_set = true; mcc_src = resp->source_id;
   │    │         iwl_mei_set_country_code()
   │    └─ IS_ERR_OR_NULL ─► IWL_WARN + return（软降级）
   ├─ apply_status = regulatory_set_wiphy_regd_sync(wiphy, regulatory_domain)
   ├─ kfree(regulatory_domain)
   └─ if (apply_status) IWL_WARN（软降级，函数返回 void）
│
└─（继续执行上游默认流程）
   retval = iwl_mvm_init_fw_regd(mvm, true)
   └─ 以当前 wiphy->regd->alpha2 重放给固件
      · 若前一步成功写入 "CN"：重放 CN，二次确认，不覆盖
      · 若前一步软降级：按上游默认 regd 继续，设备仍可用
```

### 3.1 关键时序说明

`iwl_mvm_init_mcc()` 在驱动启动的两个阶段都会被调用，且均持有 `mvm->mutex`：

1. `mvm/ops.c` — INIT ucode 阶段（设置 `REGULATORY_WIPHY_SELF_MANAGED` 后）；
2. `mvm/fw.c` — RUN ucode 阶段（非 Ct-kill 时）。

两个阶段都执行强制 MCC，保证 RUN 固件也获得目标国家码。`iwl_mvm_get_regdomain()` 内部有 `lockdep_assert_held(&mvm->mutex)`，两处调用点均满足。

### 3.2 `mvm->lar_regdom_set = false` 的作用

与上游一致：固件 LAR 监管域尚未确认期间，禁止可能触发固件崩溃的扫描操作。当 `iwl_mvm_get_regdomain()` 成功收到固件回应时，会将其置回 `true`；若软降级，上游默认流程也会正确处理该标志。

---

## 4. 稳健性优化

| 设计 | 规避的风险 |
|---|---|
| **软降级（`void` 返回 + `IWL_WARN`）** | 固件拒绝 MCC、解析失败、`regulatory_set_wiphy_regd_sync` 失败时，仅告警并回退上游默认 LAR 流程，**绝不令 `iwl_mvm_init_mcc()` 返回错误**，避免驱动初始化失败导致无线设备彻底不可用 |
| **严格 2 位大写 A-Z 校验** | 拒绝 `cn`、`C1`、`CHINA`、`CN\n` 等非法/歧义输入；不使用 locale 相关的 `isalpha()`，行为确定；非法参数只告警不生效 |
| **空值即透传** | 未配置 `force_mcc` 时零侵入，与未打补丁的上游驱动行为完全一致 |
| **宏集中可调参数** | 码长、MCC 来源、字符判定均为宏，后期调整无需改动运行时逻辑 |
| **字段置于结构体末尾** | 不改变 `struct iwl_mod_params` 既有成员偏移，降低 ABI 影响 |
| **不禁用 LAR** | 规避新版固件禁用 LAR 后崩溃的风险；固件内部状态与 cfg80211 监管域保持一致 |
| **所有权清晰** | `regulatory_domain` 在 `regulatory_set_wiphy_regd_sync` 后立即 `kfree`，无内存泄漏 |
| **`0444` 只读参数** | 防止运行时误改导致状态不一致 |

---

## 5. 与上游默认流程的兼容性与 ABI 分析

### 5.1 为什么 `iwl_mvm_init_fw_regd(mvm, true)` 不会覆盖 `force_mcc`

该函数（`mvm/mac80211.c`）的核心逻辑是：

```c
r = wiphy_dereference(mvm->hw->wiphy, mvm->hw->wiphy->regd);
if (!r) return -ENOENT;
...
regd = iwl_mvm_get_regdomain(mvm->hw->wiphy, r->alpha2, used_src, &changed);
```

它读取的是**当前 wiphy 的 regd**。强制 MCC 成功时已通过 `regulatory_set_wiphy_regd_sync()` 把 wiphy 设为目标国家（如 `CN`），因此 `r->alpha2` 就是 `CN`，`init_fw_regd` 会把 `CN` 重放给固件并再次同步——是**二次确认**而非覆盖。这是"成功后无需提前 `return`"的依据。

### 5.2 `iwldvm` / `iwlmld` 未覆盖的 ABI 评估

`dkms.conf` 声明构建 4 个模块（`iwlwifi`、`iwldvm`、`iwlmvm`、`iwlmld`），但 DKMS 安装时仅覆盖二进制发生变化的 `iwlwifi` 与 `iwlmvm`，对未变化的 `iwldvm`、`iwlmld` 报 `already installed (unversioned module)` 并跳过。`iwlwifi_mod_params` 虽为共享结构（被 `dvm`/`mvm`/`mld` 多处引用），但：

- 新字段 `force_mcc` 位于结构体**末尾**，所有既有字段偏移不变；
- 本机内核 `# CONFIG_MODVERSIONS is not set`，无导出符号 CRC 校验不匹配问题；
- `CONFIG_MODULE_SIG_FORCE is not set` 且 SecureBoot=0，DKMS 模块可正常加载；
- AX210 使用 `iwlmvm`（已覆盖），不加载 `iwldvm`/`iwlmld`。

因此当前配置下无 ABI 风险。副作用是 DKMS 迁移了内核树中 `iwlwifi.ko.zst`、`iwlmvm.ko.zst` 至 `updates/dkms/`，使 `pacman -Qkk linux` 报告 2 个 altered files——这是 DKMS 覆盖同名内核模块的标准行为，内核升级时 `linux` 包会恢复原文件、dkms hook 重新覆盖，可自愈。

### 5.3 已知边界

固件后续仍可能通过 `iwl_mvm_rx_chub_update_mcc()` 等异步通知推送 MCC 更新并改写 wiphy regd。这是 LAR 机制的固有特性、参考方案共有的边界；在 LAR 停在 `country 00` 的场景下固件无法推断出有效国家码，通常不会推送覆盖。

---

## 6. 编码规范遵守情况

| 约定 | 落实 |
|---|---|
| Doxygen 注释 | `struct iwl_mod_params.force_mcc`、3 个宏、`iwl_mvm_apply_forced_mcc()` 均含 `@brief` / `@param[in]` / `@return` / `@note`，便于 clangd、C/C++ IntelliSense 引用 |
| 英文全拼变量名 | `forced_country_code`、`regulatory_domain`、`apply_status`，无含义不明的缩写；宏名全大写并以 `IWLWIFI_FORCE_MCC_` 前缀内聚 |
| 模块化 | 将强制 MCC 逻辑独立为 `static void iwl_mvm_apply_forced_mcc()`，不内联堆叠在 `iwl_mvm_init_mcc()` 中 |
| 宏定义可调参数 | `IWLWIFI_FORCE_MCC_CODE_LENGTH`、`IWLWIFI_FORCE_MCC_SOURCE`、`IWLWIFI_FORCE_MCC_IS_UPPER_LETTER` 全部集中于 `mvm/nvm.c`，无硬编码规则 |

---

## 7. 参考

- 实现参考：[zhuanlan.zhihu.com/p/2089421246383577044](https://zhuanlan.zhihu.com/p/2089421246383577044)
- Intel LAR / `no IR` / `self-managed` 背景：ArchWiki、linux-wifi-hotspot 文档及本机 `iw reg get` / `iw phy` 实测
- 内核源码：`archlinux/linux` `v7.3.9-arch1` 的 `drivers/net/wireless/intel/iwlwifi/`

完整致谢与参考范围见 [CREDITS.md](CREDITS.md)；设计决策与方案对比见 [DESIGN.md](DESIGN.md)。

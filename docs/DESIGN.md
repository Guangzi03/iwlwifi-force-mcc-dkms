# 设计文档

[English](DESIGN.en.md) | [返回总览](../README.md)

本文档记录本包的设计目标、约束、候选方案对比与关键设计决策（Design Decision Record），说明"为什么这样实现"。实现细节见 [ARCHITECTURE.md](ARCHITECTURE.md)，打包机制见 [PACKAGE_STRUCTURE.md](PACKAGE_STRUCTURE.md)。

---

## 1. 设计目标

1. **解锁 5 GHz AP**：让受 Intel LAR 限制而停在 `country 00` 的网卡能够作为 AP 在授权 5 GHz 信道（CN 下 149–165）主动发射。
2. **不破坏固件稳定性**：不对抗或禁用 LAR，避免新版固件崩溃。
3. **默认零侵入**：未配置参数时行为与上游驱动完全一致；不擅自替用户设定国家码（合规由用户负责）。
4. **稳健降级**：任何异常输入或固件拒绝都不能让无线设备不可用。
5. **pacman 可管理 + 随内核自动重编**：以标准 Arch DKMS 包交付，纳入 pacman 数据库，内核升级无需手工干预。
6. **可维护、可读、可复现**：遵守 Doxygen / 英文全拼 / 模块化 / 宏定义规范；随仓库提供洁净源码与校验和。

---

## 2. 约束与前提

- 仅作用于支持 LAR 的 `iwlmvm`（`iwl_mvm_is_lar_supported(mvm)` 为真）路径；无 LAR 的固件直接返回，不受影响。
- 必须持有 `mvm->mutex` 才能调用 `iwl_mvm_get_regdomain()`（内核 lockdep 断言）。
- 固件对特定 MCC 的接受与否由固件决定，驱动侧只能请求并软降级。
- 6 GHz 频段不在本方案范围内（参考文章亦明确排除）。
- 无线电合规性由用户填写正确国家码并保证，本包仅提供机制。

---

## 3. 候选方案对比

| 方案 | 原理 | 优点 | 缺点 / 风险 | 结论 |
|---|---|---|---|---|
| A. `iw reg set CN` | 通过 cfg80211 设置全局监管域 | 无需编译 | 对 `self-managed` wiphy 无效，固件 MCC 不变 | ❌ 排除 |
| B. 免编译扫描触发 LAR | 主动扫描 5 GHz 网络促使固件学习国家码 | 无需编译、无风险 | 本机实测扫描后仍 `country 00`，不稳定、依赖周边 AP | ❌ 实测失败 |
| C. `lar_disable=1` / AUR `iwlwifi-lar-disable-dkms` | 禁用 LAR，配合手动 regdomain | 思路直接 | 参数自 Linux 5.5 移除；AUR 恢复补丁在新内核/固件上导致 `LINK_CONFIG_CMD` 固件崩溃（Bugzilla #205695）；驱动与固件 LAR 状态不一致 | ❌ 排除（高风险） |
| D. hostapd LAR 补丁（tildearrow） | AP 启动前先扫描触发 LAR | 不改内核 | 依赖附近存在广播国家代码的 AP，实测多次扫描仍 `country 00` | ❌ 排除（依赖环境） |
| E. 外置 USB 无线网卡 | 换用不受 LAR 限制的网卡 | 不动内核 | 需额外硬件，非软件修复 | ❌ 不作为软件方案 |
| **F. `force_mcc` 模块参数（采纳）** | 在 `iwl_mvm_init_mcc()` 主动以 `MCC_SOURCE_BIOS` 向固件发送目标 MCC | 不禁用 LAR、不崩溃、默认安全、配置简单 | 属社区 workaround，上游最终修复仍需 Intel 固件配合 | ✅ **采纳** |

方案 F 的本质是"不与 LAR 对抗，而是给它正确的国家代码"：驱动启动本就会用 `MCC_UPDATE_CMD` 同步 MCC，只需在初始化时优先提供用户指定的 MCC。

---

## 4. 关键设计决策（Decision Record）

### D1：软降级而非返回 `-EIO`

- **参考实现**：原方案在 `IS_ERR_OR_NULL(regd)` 时 `return -EIO`，会让 `iwl_mvm_init_mcc()` 向上返回错误，可能导致驱动初始化失败、网卡不可用。
- **本包决策**：将强制 MCC 逻辑独立为 `static void iwl_mvm_apply_forced_mcc()`，异常时仅 `IWL_WARN` 告警并 `return`，继续执行上游默认 LAR 流程。
- **理由**：一个可选的用户参数绝不应让设备变砖；告警足以让用户从日志发现问题。

### D2：严格校验 2 位大写 A-Z

- **参考实现**：`force_mcc` 未做格式校验，直接送固件。
- **本包决策**：校验 `strlen == 2` 且两字符均为 `'A'..'Z'`（宏 `IWLWIFI_FORCE_MCC_IS_UPPER_LETTER`），非法输入 `IWL_WARN` 并忽略。
- **理由**：避免 `isalpha()` 的 locale 依赖；ISO 3166 alpha-2 本就是 2 位大写；早失败、明确告警。

### D3：宏集中在 `mvm/nvm.c`

- **参考实现**：规则分散或硬编码。
- **本包决策**：`IWLWIFI_FORCE_MCC_CODE_LENGTH`、`IWLWIFI_FORCE_MCC_SOURCE`、`IWLWIFI_FORCE_MCC_IS_UPPER_LETTER` 三个宏集中于使用它们的 `mvm/nvm.c`，均带 Doxygen 注释。
- **理由**：符合"可调参数用宏定义"约定，且避免把 MCC 来源枚举等实现细节泄漏到共享头文件 `iwl-modparams.h`（头文件内聚性）。

### D4：成功后不提前 `return`

- **决策**：`iwl_mvm_apply_forced_mcc()` 成功后继续执行上游 `iwl_mvm_init_fw_regd(mvm, true)`。
- **理由**：该函数读取当前 `wiphy->regd->alpha2`（此时已是 `CN`）重放给固件，是对强制 MCC 的二次确认而非覆盖；且保留上游对 `used_src`、`iwl_mvm_get_current_regdomain()` 等状态的正常维护，减少与上游分叉。

### D5：标准 DKMS 包而非直接拷贝 `.ko` 或自定义 hook

- **决策**：`PKGBUILD` + `dkms.conf` + `/usr/src/` 源码交付，复用 `dkms` 自带 pacman hook，无 `.install` 脚本。
- **理由**：完全符合 Arch DKMS / Kernel module package guidelines；内核升级自动重编重安装；`pacman -R` 可干净卸载；避免手写 hook 与 `dkms` 自带 hook 冲突。

### D6：`force_mcc` 置于结构体末尾、参数只读 `0444`

- **决策**：`char *force_mcc;` 加在 `struct iwl_mod_params` 末尾；`module_param_named(..., charp, 0444)`。
- **理由**：不改变既有字段偏移（ABI 友好，见 [SYSTEM_REQUIREMENTS.md](SYSTEM_REQUIREMENTS.md)）；加载后不可运行时修改，防止状态不一致。

### D7：默认不启用 + `backup` 配置

- **决策**：modprobe 配置默认注释掉 `force_mcc`，并声明为 `backup`。
- **理由**：合规优先（不同国家允许信道不同）；包升级时保留用户修改；降低误用风险。

---

## 5. 架构分层

```
┌─────────────────────────────────────────────────────────────┐
│ 用户层：/etc/modprobe.d/iwlwifi-force-mcc.conf (backup)     │
│         options iwlwifi force_mcc=CN                        │
├─────────────────────────────────────────────────────────────┤
│ 打包/自动化层：PKGBUILD → makepkg → pacman -U               │
│         dkms pacman hooks → dkms add/build/install/depmod   │
├─────────────────────────────────────────────────────────────┤
│ 模块参数层：iwl-modparams.h (struct 字段)                   │
│             iwl-drv.c (module_param_named, 0444)            │
├─────────────────────────────────────────────────────────────┤
│ 核心逻辑层：mvm/nvm.c                                       │
│   iwl_mvm_init_mcc() → iwl_mvm_apply_forced_mcc()           │
│   → iwl_mvm_get_regdomain() → MCC_UPDATE_CMD → 固件         │
│   → regulatory_set_wiphy_regd_sync() → cfg80211 regdomain   │
└─────────────────────────────────────────────────────────────┘
```

---

## 6. 已知权衡与限制

- 固件后续 LAR 异步通知（如 `iwl_mvm_rx_chub_update_mcc()`）理论上可覆盖 wiphy regd；在 `country 00` 场景固件推断不出有效国家码，通常不触发，属参考方案共有的边界。
- 源码基线绑定 `v7.3.9-arch1`；未来内核 iwlwifi 内部 API 破坏性变更时需更新 tarball 与补丁（详见 [SYSTEM_REQUIREMENTS.md](SYSTEM_REQUIREMENTS.md)）。
- 补丁只影响 `iwlwifi`/`iwlmvm` 二进制，`iwldvm`/`iwlmld` 未变化而被 DKMS 跳过覆盖（无害，详见 [ARCH_COMPLIANCE.md](ARCH_COMPLIANCE.md)）。

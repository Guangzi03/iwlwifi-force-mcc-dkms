# 致谢与参考

[English](CREDITS.en.md) | [返回总览](../README.md)

本项目站在多个开源项目与技术文章的肩膀上。以下逐项列出使用到的参考项目、作者及**参考内容范围**，以明确归属与边界。

---

## 1. 核心实现思路参考

### tianqi（技术白）— 知乎文章与 Gitee 项目

- **知乎文章**：《Intel 无线网卡 Linux 系统下开热点跑不满速？5GHz 无法开启的原因与完整解决方法（AX200/AX201/AX203/AX210）》，发布于 2026-10-02，作者主页 `https://www.zhihu.com/people/tianqi-25-52`，链接：`https://zhuanlan.zhihu.com/p/2089421246383577044`
- **Gitee 项目**：`https://gitee.com/tianqi256/iwlwifi-force-mcc`（许可 GPL-2.0）

**参考内容范围**：
- `force_mcc` 模块参数的设计思路：不禁用 LAR，而在 `iwl_mvm_init_mcc()` 中通过 `iwl_mvm_get_regdomain(..., MCC_SOURCE_BIOS, NULL)` 向固件发送目标 MCC。
- 问题根因分析（Intel LAR / `country 00` / `no IR`）、常见失败方案（`lar_disable`、`iwlwifi-lar-disable-dkms`、hostapd LAR 补丁）的对比，以及 149–165 信道与合规提示。

**本包的差异与改造**：
- 将参考实现中 `return -EIO` 的硬失败改为**软降级**（`void` 返回 + `IWL_WARN` + 回退上游 LAR），避免驱动初始化失败。
- 新增**严格输入校验**（仅 2 位大写 A-Z，宏判定，避免 `isalpha()` locale 差异）。
- 将规则集中为 **Doxygen 注释的宏**并独立为模块化辅助函数 `iwl_mvm_apply_forced_mcc()`；`force_mcc` 置于结构体末尾。
- 以**标准 Arch DKMS 包**（`PKGBUILD` + `dkms.conf` + pacman hook）替代手动 `make`/`cp`/`depmod`，纳入 pacman 管理并随内核升级自动重编重安装。
- 补充完整中英双语文档、示例与测试体系。

---

## 2. 问题背景参考

### weixin_29229261 — CSDN 博客

- **文章**：《Linux下Intel AX200/AX210 5G热点失效？三种修复方案全解析》，发布于 2026-09-20，链接：`https://blog.csdn.net/weixin_29229261/article/details/166150191`

**参考内容范围**：问题现象分类（热点起不来 / 连不上 / 频繁掉线）、固件与内核版本、`iw reg get` 监管域与 DFS 信道等排查背景。未采用其修复方案代码。

---

## 3. 上游与生态项目

| 项目 / 来源 | 作者 / 维护者 | 参考内容范围 |
|---|---|---|
| [archlinux/linux](https://github.com/archlinux/linux) `v7.3.9-arch1` | Arch Linux 内核团队 | `drivers/net/wireless/intel/iwlwifi` 洁净源码（本包分发的源码基线） |
| Linux 内核 `iwlwifi` 驱动 | Linux 内核贡献者、Intel Corporation | `iwl_mvm_init_mcc()`、`iwl_mvm_get_regdomain()`、`iwl_mvm_init_fw_regd()` 等上游实现 |
| [dkms](https://github.com/dell/dkms) | Dell / DKMS 维护者 | 动态内核模块构建框架与 pacman hook |
| Arch Linux 官方文档 | Arch Linux 社区 | DKMS / Kernel module / Creating packages 规范、`alpm-hooks(5)`、`dkms(8)`（详见 [ARCH_COMPLIANCE.md](ARCH_COMPLIANCE.md)） |
| [Kernel Bugzilla #206469](https://bugzilla.kernel.org/show_bug.cgi?id=206469) / [#205695](https://bugzilla.kernel.org/show_bug.cgi?id=205695) | 内核社区 | `lar_disable` 移除与固件崩溃的背景依据 |
| [AUR iwlwifi-lar-disable-dkms](https://aur.archlinux.org/packages/iwlwifi-lar-disable-dkms) | AUR 维护者 | 反面对比案例（新固件崩溃风险） |
| [tildearrow: making hostapd LAR-friendly](https://tildearrow.org/?p=post&month=7&year=2022&item=lar) | tildearrow | 反面对比案例（扫描触发依赖环境） |
| [Keep a Changelog](https://keepachangelog.com/) | Keep a Changelog 社区 | `CHANGELOG.md` 格式约定 |

---

## 4. 许可归属

- 内核源码与补丁衍生改动遵循 GPL-2.0-only（部分上游文件按其文件头为 BSD-3-Clause 或双许可），完整许可见 [LICENSE](../LICENSE)。
- 上游版权归各自作者所有；本包不主张对上游代码的所有权。

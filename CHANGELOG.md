# 变更日志

[English](CHANGELOG.en.md) | [简体中文](README.md)

本项目遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/) 约定，版本号对应上游内核源码基线 `v7.3.9-arch1`（`pkgver`），打包修订号对应 `pkgrel`。

---

## [Unreleased] - 2026-12-29

### 新增
- 新增 AUR 就绪构建目录 `Subpro/AUR/`（`PKGBUILD` / `.SRCINFO` / `LICENSE`）：`source` 指向 GitHub 固定 tag，AUR 版本可经 `yay -S iwlwifi-force-mcc-dkms` 安装。
- 新增 `conflicts=('iwlwifi-lar-disable-dkms')`（本地版与 AUR 版一致），避免与同类覆盖 `iwlwifi` 的 DKMS 包并存导致模块互相覆盖。
- 新增 `_tag='v7.3.9-1'` 常量使 AUR `source` URL 与 `pkgver`/`pkgrel` 解耦：日常递增 `pkgrel` 不再需要打新 tag，避免 404 断链。
- 新增 AUR 元数据一致性只读校验脚本 `examples/verify-aur-srcinfo.sh`（校验 `.SRCINFO` 与 `PKGBUILD` 一致、`_tag` 解耦、source/sha256sums 对齐；`--online` 加联网校验）。
- 新增中英双语 `docs/AUR_MAINTENANCE.md`：AUR 维护 SOP，覆盖 `.SRCINFO` 铁律、内核大版本升级清单、上游 LAR 重构/broken 处理与首次提交流程。

### 文档
- 同步更新 README、`PACKAGE_STRUCTURE`、`DEVELOPMENT`、`ARCH_COMPLIANCE`、`examples/README`（中英双语）的目录树、文档索引与交叉引用。

---

## [7.3.9-1] - 2026-12-29

### 新增
- 新增 `force_mcc` 模块参数（`charp`，只读 `0444`），用于手动指定固件 LAR 国家代码（ISO 3166 alpha-2 两位大写字母）。
- 新增 `iwl_mvm_apply_forced_mcc()` 模块化辅助函数与 3 个可调宏（`IWLWIFI_FORCE_MCC_CODE_LENGTH`、`IWLWIFI_FORCE_MCC_SOURCE`、`IWLWIFI_FORCE_MCC_IS_UPPER_LETTER`），集中放置于 `mvm/nvm.c`。
- 新增标准 DKMS 打包：`PKGBUILD`、`dkms.conf`、`iwlwifi-src-7.3.9-arch1.tar.zst`，产物 `iwlwifi-force-mcc-dkms-7.3.9-1-x86_64.pkg.tar.zst` 由 pacman 管理。
- 新增 `/etc/modprobe.d/iwlwifi-force-mcc.conf`（`backup` 文件），默认不启用并附 CN 示例与合规提示。
- 新增完整中英双语文档体系：根目录 `README`、`LICENSE`、`CHANGELOG`、`INSTALL`；`docs/` 下 10 个专题文档；`examples/` 配置示例、校验脚本与验证样例。
- 新增 `.gitignore`，排除构建产物与本地内核开发树。

### 稳健性 / 设计
- 软降级：固件拒绝 MCC、参数非法或设置 regdomain 失败时，仅 `IWL_WARN` 告警并回退上游默认 LAR 流程，绝不导致驱动初始化失败。
- 严格输入校验：仅接受空值或 2 位大写 A-Z，避免 `isalpha()` 的 locale 差异。
- 不禁用 LAR，避免新版固件崩溃；强制 MCC 成功后上游 `iwl_mvm_init_fw_regd()` 二次确认而不覆盖。
- `force_mcc` 置于 `struct iwl_mod_params` 末尾，既有字段偏移不变。

### 验证
- 本机 `7.3.9-arch1-1` + Intel AX210 实测：启用 `force_mcc=CN` 后 `phy#5 (self-managed)` 由 `country 00` 变为 `country CN`，5735–5835 MHz（149–165 信道）无 `no IR` / `PASSIVE-SCAN`，获得 `(6, 22)` 发射功率。
- `dkms status` 为 `installed`；`modinfo`/`modprobe` 加载 `updates/dkms` 版本；内核日志无 `force_mcc` / LAR 告警。

### 参考
- 实现思路参考知乎作者 tianqi（技术白）文章与 Gitee 项目 `tianqi256/iwlwifi-force-mcc`，并在此基础上改造为软降级 + 严格校验 + 宏定义 + 标准 DKMS 包；详见 [docs/CREDITS.md](docs/CREDITS.md)。

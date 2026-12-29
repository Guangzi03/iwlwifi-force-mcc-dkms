# iwlwifi-force-mcc-dkms

[English](README.en.md) | 简体中文

一个面向 Arch Linux 的 **DKMS 内核模块包**，为 Intel `iwlwifi` 驱动新增 `force_mcc` 模块参数，用于手动指定固件监管域国家代码（ISO 3166 alpha-2），从而解决因 **Intel LAR（Location-Aware Regulatory）机制**停在 `country 00`、5 GHz 全部 `no IR` 而无法开启 5 GHz 热点的问题。

本包参考 [知乎作者 tianqi（技术白）的方案](https://zhuanlan.zhihu.com/p/2089421246383577044) 与 [Gitee 项目 `tianqi256/iwlwifi-force-mcc`](https://gitee.com/tianqi256/iwlwifi-force-mcc) 实现，并改造为**软降级**、**严格输入校验**、**宏定义集中参数**与**标准 DKMS 打包**，可被 `pacman` 完整管理并随内核更新自动重编重安装。

---

## 问题背景

部分 Intel 无线网卡（如 AX210 / `iwlwifi` + `iwlmvm`）在 Arch Linux 上，固件 LAR 自主推断监管域失败时会停留在：

```
phy#0 (self-managed)
country 00: DFS-UNSET
```

此时 5 GHz 信道全部带有 `no IR`（No Initiate Radiation，禁止主动发射）：可以作为 STA 连接热点、可以被动扫描，但**无法作为 AP 主动发射 beacon**，因此热点面板提示激活失败。由于 wiphy 是 `self-managed`，`sudo iw reg set CN` 对此无效；禁用 LAR（`lar_disable=1` 自 Linux 5.5 移除，AUR 恢复补丁在新固件上会崩溃）又风险不可控。

解决办法不是对抗 LAR，而是在驱动初始化阶段主动通过 `MCC_UPDATE_CMD` 告知固件正确的国家码，引导 LAR 同步到目标监管域：`force_mcc=CN` 后，`iw reg get` 中该 wiphy 变为 `country CN`，5735–5835 MHz（信道 149–165）获得主动发射能力。

---

## 版本特色

| 特色 | 说明 |
|---|---|
| **pacman 可管理** | 标准 `PKGBUILD` 构建为 `iwlwifi-force-mcc-dkms-7.3.9-1-x86_64.pkg.tar.zst`，源码、补丁、配置全部纳入 pacman 数据库，可 `pacman -Ql` / `-Qkk` / `-R` 管理 |
| **随内核更新自动重编重安装** | 由 `dkms` 自带的 pacman hook 触发，无需 `.install` 脚本、无需手动干预；模块安装到 `/lib/modules/<kver>/updates/dkms/`，`depmod` 时优先级高于内核内置模块 |
| **稳健性优化** | 软降级：固件拒绝或参数非法时仅 `IWL_WARN` 告警并回退上游默认 LAR 流程，绝不导致驱动初始化失败或设备不可用；严格校验 2 位大写 ISO 3166 alpha-2 |
| **规范编程** | 遵循 Doxygen 注释、英文全拼变量名、模块化辅助函数、可调参数全部以宏定义集中 |
| **默认安全** | `/etc/modprobe.d/iwlwifi-force-mcc.conf` 声明为 `backup` 文件，默认不启用，附 CN 示例注释，由用户按所在地区法规自行启用 |
| **源码可复现** | 携带与 `v7.3.9-arch1` 精确对应的洁净 iwlwifi 源码 tarball 与 `force-mcc.patch`，`sha256sums` 校验；clone 后无需联网拉取内核源码即可构建 |

---

## 核心原理速览

```
modprobe iwlwifi force_mcc=CN
        │
        ▼
iwl_mvm_init_mcc()  [mvm/nvm.c]        ← 驱动初始化，已持有 mvm->mutex
        │
        ├─ !iwl_mvm_is_lar_supported() ──► return 0（无 LAR，保持上游行为）
        │
        ▼
iwl_mvm_apply_forced_mcc()  [新增模块化函数]
        │
        ├─ 空值 / NULL ─────────────────► return（保持上游 LAR）
        ├─ 非 2 位大写 A-Z ────────────► IWL_WARN + return（软降级）
        ├─ mvm->lar_regdom_set = false   （防止固件未设 LAR 期间扫描崩溃）
        ├─ iwl_mvm_get_regdomain(wiphy, "CN", MCC_SOURCE_BIOS, NULL)
        │        └─ 向固件发 MCC_UPDATE_CMD；成功时置 lar_regdom_set=true、mcc_src
        │        └─ 固件拒绝 (IS_ERR_OR_NULL) ─► IWL_WARN + return（软降级）
        ├─ regulatory_set_wiphy_regd_sync(wiphy, regd) + kfree(regd)
        │        └─ 失败 ─► IWL_WARN（软降级，void 返回）
        ▼
iwl_mvm_init_fw_regd(mvm, true)  [上游默认流程，继续执行]
        └─ 读取当前 wiphy->regd->alpha2（此时已是 CN）重放给固件
           → 不但不覆盖，反而二次确认 CN
```

详细原理、逐文件改动与稳健性分析见 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)，设计决策与方案对比见 [docs/DESIGN.md](docs/DESIGN.md)。

---

## 快速开始

前置条件：Arch Linux、`base-devel`、`dkms`、与当前内核匹配的 `linux-headers`，且以**普通用户**运行 `makepkg`。详见 [INSTALL.md](INSTALL.md)。

```bash
git clone <仓库地址> iwlwifi-force-mcc-dkms
cd iwlwifi-force-mcc-dkms
makepkg -si                      # 编译并安装（会调用 sudo 提权）
```

启用国家代码（按所在地区法规填写，例如中国大陆 CN）：

```bash
sudo sed -i 's/^# options iwlwifi force_mcc=CN/options iwlwifi force_mcc=CN/' \
  /etc/modprobe.d/iwlwifi-force-mcc.conf
sudo modprobe -r iwlmvm iwlwifi
sudo modprobe iwlwifi
iw reg get                       # 应看到 phy#N (self-managed) country CN
```

一键只读校验：`sh examples/verify-force-mcc.sh`；完整的使用、验证、卸载与故障排查见 [docs/USAGE.md](docs/USAGE.md)。

> **无线电合规提醒**：仅在所在国家或地区允许的信道上发射。以 CN 为例，5150–5250 MHz（信道 36–48）为被动扫描/室内受限，5 GHz 热点请使用 149–165 信道。请自行确认并遵守当地法规。

---

## 项目目录结构

```
iwlwifi-force-mcc-dkms/
├── README.md / README.en.md        # 中英文总览与导航
├── LICENSE                         # GPL-2.0 全文 + 双语许可说明
├── CHANGELOG.md / .en.md           # 变更日志
├── INSTALL.md / .en.md             # 安装说明（非 pacman .install 脚本）
├── PKGBUILD                        # Arch 打包脚本（makepkg 入口）
├── dkms.conf                       # DKMS 构建配置（@PKGVER@ 由 PKGBUILD 注入）
├── force-mcc.patch                 # 内核源码核心补丁（3 个文件）
├── iwlwifi-force-mcc.conf          # modprobe 配置模板（默认注释，backup 文件）
├── iwlwifi-src-7.3.9-arch1.tar.zst # 与 v7.3.9-arch1 对应的洁净源码 tarball
├── .gitignore                      # 排除构建产物与本地内核开发树
├── Subpro/AUR/                     # AUR 提交专用构建文件（PKGBUILD/.SRCINFO/LICENSE）
├── docs/                           # 中英双语专题文档（见文档索引）
└── examples/                       # 配置示例、校验脚本、验证样例
    ├── README.md / .en.md
    ├── iwlwifi-force-mcc.conf.example
    ├── verify-force-mcc.sh
    ├── verify-aur-srcinfo.sh
    └── iw-reg-get-verify.example.txt
```

说明：构建产物 `*.pkg.tar.zst` 与本地内核开发树 `linux-src/` 由 `.gitignore` 排除，不入库。

---

## 文档索引（全部中英双语）

### 根目录标准文件

| 文档 | 中文 | English |
|---|---|---|
| 项目总览 | [README.md](README.md) | [README.en.md](README.en.md) |
| 许可（GPL-2.0 全文） | [LICENSE](LICENSE) | [LICENSE](LICENSE) |
| 变更日志 | [CHANGELOG.md](CHANGELOG.md) | [CHANGELOG.en.md](CHANGELOG.en.md) |
| 安装说明 | [INSTALL.md](INSTALL.md) | [INSTALL.en.md](INSTALL.en.md) |

### `docs/` 专题文档

| 主题 | 中文 | English |
|---|---|---|
| 功能、LAR 原理、逻辑流程、稳健性优化 | [ARCHITECTURE.md](docs/ARCHITECTURE.md) | [ARCHITECTURE.en.md](docs/ARCHITECTURE.en.md) |
| 设计目标、方案选型对比、设计决策 | [DESIGN.md](docs/DESIGN.md) | [DESIGN.en.md](docs/DESIGN.en.md) |
| 目录结构、PKGBUILD 逻辑、DKMS 自动重编原理 | [PACKAGE_STRUCTURE.md](docs/PACKAGE_STRUCTURE.md) | [PACKAGE_STRUCTURE.en.md](docs/PACKAGE_STRUCTURE.en.md) |
| Arch 软件包/内核模块/DKMS/hook 规范遵守情况 | [ARCH_COMPLIANCE.md](docs/ARCH_COMPLIANCE.md) | [ARCH_COMPLIANCE.en.md](docs/ARCH_COMPLIANCE.en.md) |
| 拉取、编译、安装、启用、验证、卸载 | [USAGE.md](docs/USAGE.md) | [USAGE.en.md](docs/USAGE.en.md) |
| 系统化故障排查矩阵 | [TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) | [TROUBLESHOOTING.en.md](docs/TROUBLESHOOTING.en.md) |
| 开发：本地构建、测试流程、编译环境准备、编码规范 | [DEVELOPMENT.md](docs/DEVELOPMENT.md) | [DEVELOPMENT.en.md](docs/DEVELOPMENT.en.md) |
| 测试方案、复现步骤、验证标准 | [TESTING.md](docs/TESTING.md) | [TESTING.en.md](docs/TESTING.en.md) |
| 系统环境要求、ABI 风险、Secure Boot、兼容性矩阵 | [SYSTEM_REQUIREMENTS.md](docs/SYSTEM_REQUIREMENTS.md) | [SYSTEM_REQUIREMENTS.en.md](docs/SYSTEM_REQUIREMENTS.en.md) |
| 致谢：参考项目、作者与参考内容范围 | [CREDITS.md](docs/CREDITS.md) | [CREDITS.en.md](docs/CREDITS.en.md) |
| AUR 维护 SOP：`.SRCINFO`、内核升级、broken 处理 | [AUR_MAINTENANCE.md](docs/AUR_MAINTENANCE.md) | [AUR_MAINTENANCE.en.md](docs/AUR_MAINTENANCE.en.md) |

### `examples/` 示例

| 内容 | 路径 |
|---|---|
| 示例说明 | [examples/README.md](examples/README.md) / [.en.md](examples/README.en.md) |
| modprobe 配置示例（多地区） | [examples/iwlwifi-force-mcc.conf.example](examples/iwlwifi-force-mcc.conf.example) |
| 一键只读校验脚本（运行环境） | [examples/verify-force-mcc.sh](examples/verify-force-mcc.sh) |
| AUR 元数据一致性校验脚本 | [examples/verify-aur-srcinfo.sh](examples/verify-aur-srcinfo.sh) |
| `iw reg get` 验证样例输出 | [examples/iw-reg-get-verify.example.txt](examples/iw-reg-get-verify.example.txt) |

---

## 本机验证状态

在 `7.3.9-arch1-1` 内核 + Intel AX210 上实测：启用 `options iwlwifi force_mcc=CN` 并重载驱动后，`iw reg get` 中 `phy#5 (self-managed)` 由 `country 00` 变为 `country CN`，5735–5835 MHz（信道 149–165）获得 `(6, 22)` 发射功率且无 `no IR` / `PASSIVE-SCAN`；`/sys/module/iwlwifi/parameters/force_mcc` 为 `CN`；内核日志无 `force_mcc` / LAR 告警。`global country 00` 保持不变属正常现象（`self-managed` wiphy 以自身 regd 为准）。

---

## 致谢与参考

感谢以下项目与作者，参考内容范围详见 [docs/CREDITS.md](docs/CREDITS.md)：

- **tianqi（技术白）**：知乎文章《Intel 无线网卡 Linux 系统下开热点跑不满速？5GHz 无法开启的原因与完整解决方法》与 Gitee 项目 `tianqi256/iwlwifi-force-mcc` —— 参考了 `force_mcc` 思路与 `MCC_UPDATE_CMD` 机制（本包在其基础上改为软降级、严格校验与 DKMS 打包）。
- **weixin_29229261**：CSDN 文章《Linux下Intel AX200/AX210 5G热点失效？三种修复方案全解析》—— 参考了问题现象与排查背景。
- **Arch Linux 社区**：内核源码、DKMS 与打包规范。
- **Linux 内核 / Intel 贡献者**：`iwlwifi` 驱动与固件 LAR 机制。

---

## 许可与官方文档

- 许可：[LICENSE](LICENSE)（`GPL-2.0-only OR BSD-3-Clause`，内核源码 GPL-2.0-only）。
- Arch 规范：[DKMS package guidelines](https://wiki.archlinux.org/title/DKMS_package_guidelines)、[Kernel module package guidelines](https://wiki.archlinux.org/title/Kernel_module_package_guidelines)、[Creating packages](https://wiki.archlinux.org/title/Creating_packages)、[alpm-hooks(5)](https://man.archlinux.org/man/alpm-hooks.5)、[dkms(8)](https://man.archlinux.org/man/dkms.8)。

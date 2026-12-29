# Arch 相关规范遵守情况

[English](ARCH_COMPLIANCE.en.md) | [返回总览](../README.md)

本文档逐条对照真实查阅的 Arch 官方文档，说明本包的遵守情况。查阅来源：

- [Arch package guidelines](https://wiki.archlinux.org/title/Arch_package_guidelines)
- [Creating packages](https://wiki.archlinux.org/title/Creating_packages)
- [PKGBUILD(5)](https://man.archlinux.org/man/PKGBUILD.5)
- [Makepkg(8)](https://man.archlinux.org/man/makepkg.8)
- [Kernel module package guidelines](https://wiki.archlinux.org/title/Kernel_module_package_guidelines)
- [DKMS package guidelines](https://wiki.archlinux.org/title/DKMS_package_guidelines)
- [alpm-hooks(5)](https://man.archlinux.org/man/alpm-hooks.5)
- [dkms(8)](https://man.archlinux.org/man/dkms.8) / [Dynamic Kernel Module Support (ArchWiki)](https://wiki.archlinux.org/title/Dynamic_Kernel_Module_Support)

---

## 1. 通用打包规范（Creating packages / PKGBUILD）

| 规范要求 | 本包实现 | 结论 |
|---|---|---|
| `PKGBUILD` 为 Bash 可解释脚本，包含必需变量 `pkgname`、`pkgver`、`pkgrel`、`arch` | 齐全：`pkgname=iwlwifi-force-mcc-dkms`、`pkgver=7.3.9`、`pkgrel=1`、`arch=('x86_64')` | ✅ |
| 使用 `srcdir` / `pkgdir` 绝对路径，不硬编码工作目录 | `prepare()` 用 `${srcdir}/force-mcc.patch`；`package()` 用 `${pkgdir}/...` | ✅ |
| `package()` 必须定义；`prepare()` 用于解包后打补丁且只跑一次 | `prepare()` 打补丁；`package()` 安装文件 | ✅ |
| `build()` 与 `package()` 非交互（避免破坏 `--log`） | 全程非交互命令（patch / install / sed / cp） | ✅ |
| 文件安装到 `$pkgdir/usr/...`，**禁止** `/usr/local` | 全部安装到 `${pkgdir}/usr/src/...` 与 `${pkgdir}/etc/modprobe.d/...`；无 `/usr/local` | ✅ |
| `makepkg` 以**非 root** 运行 | 构建以普通用户执行，仅 `pacman -U` 提权 | ✅ |
| `source` 与 `sha256sums` 一致，保证可复现 | 4 个源文件逐一对应 sha256，经 `sha256sum` 复核一致 | ✅ |
| 产物 `pkgname-pkgver-pkgrel-arch.pkg.tar.zst` 可由 `pacman -U` 安装 | 产出 `iwlwifi-force-mcc-dkms-7.3.9-1-x86_64.pkg.tar.zst`，已实测安装 | ✅ |
| 用户可修改的配置文件声明为 `backup` | `backup=('etc/modprobe.d/iwlwifi-force-mcc.conf')` | ✅ |

---

## 2. 内核模块包规范（Kernel module package guidelines）

| 规范要求 | 本包实现 | 结论 |
|---|---|---|
| 覆盖内核同名模块应放在 `/lib/modules/X.Y.Z-arch1-1/updates`，`depmod` 优先使用 | `dkms.conf` 中 `DEST_MODULE_LOCATION` 全部为 `/updates`，安装到 `/lib/modules/<kver>/updates/dkms/` | ✅ |
| 模块包与支持文件分离，以支持多内核共存 | 内核模块由 DKMS 按内核分别编译到各自 `/lib/modules/<kver>/updates/`；支持文件（`dkms.conf`、modprobe 配置）置于共用路径 `/usr/src/`、`/etc/modprobe.d/` | ✅ |
| 覆盖模块的来源应说明与上游的关系 | 源码取自 `archlinux/linux` `v7.3.9-arch1`，补丁仅增 `force_mcc`；默认不启用，零侵入上游行为 | ✅ |

---

## 3. DKMS 包规范（DKMS package guidelines）

| 规范要求 | 本包实现 | 结论 |
|---|---|---|
| 包名在原包名后追加 `-dkms` | `pkgname=${_pkgname}-dkms`，`_pkgname=iwlwifi-force-mcc` | ✅ |
| 常用 `$_pkgname` 表示去掉 `-dkms` 的名称 | 已使用 | ✅ |
| `depends` 加入 `dkms` | `depends=('dkms')` | ✅ |
| 避免与同类覆盖 `iwlwifi` 的包并存 | `conflicts=('iwlwifi-lar-disable-dkms')` | ✅ |
| **不要**在 PKGBUILD 中加入 `linux-headers` 或任何头文件包依赖 | 未加入；`linux-headers` 为 `dkms` 的可选依赖，由用户按内核安装 | ✅ |
| 源码安装到 `/usr/src/PACKAGE_NAME-PACKAGE_VERSION` | `/usr/src/iwlwifi-force-mcc-7.3.9/` | ✅ |
| 建议 `PACKAGE_NAME=$_pkgname`、`PACKAGE_VERSION=$pkgver` | `PACKAGE_NAME="iwlwifi-force-mcc"`、`PACKAGE_VERSION="@PKGVER@"` 经 `sed` 替换成 `7.3.9` | ✅ |
| 无需在打包阶段编译模块，交给内核升级时的 pacman hook | 未定义 `build()`；编译由 `dkms` hook 完成 | ✅ |
| 补丁可在 PKGBUILD 或 `dkms.conf` 中应用 | 在 `prepare()` 中用 `patch -Np1` 应用（合法路径之一） | ✅ |
| **不得**用 `.install` 加载/卸载模块 | 无 `.install` 文件 | ✅ |
| **不得**在 `.install` 中调用 `dkms` | 无 `.install` 文件，全部由 `dkms` 自带 hook 处理 | ✅ |
| `dkms.conf` 含 `AUTOINSTALL="yes"` | 已设置 | ✅ |

---

## 4. pacman hook 规范（alpm-hooks(5)）

| 规范要求 | 本包实现 | 结论 |
|---|---|---|
| hook 放 `/usr/share/libalpm/hooks/` 或 `/etc/pacman.d/hooks/`，扩展名 `.hook` | 使用 `dkms` 包提供的 `/usr/share/libalpm/hooks/{70-dkms-install,70-dkms-upgrade,71-dkms-remove}.hook` | ✅ |
| `[Trigger]` 含 Operation/Type/Target，`[Action]` 含 When/Exec | 由 `dkms` 包维护，符合格式 | ✅ |
| `Depends` 指定 hook 依赖包、`PostTransaction` 在事务成功后运行 | `Depends = dkms`；install hook 为 `PostTransaction` | ✅ |
| 不重复造 hook（避免与 `dkms` 自带 hook 冲突） | 未自定义 hook，复用官方 `dkms` hook | ✅ |

---

## 5. DKMS 运行时规范（dkms(8)）

| 规范要点 | 本包实现 | 结论 |
|---|---|---|
| 源码树与 `dkms.conf` 位于 `/usr/src/<module>-<module-version>` | `/usr/src/iwlwifi-force-mcc-7.3.9/` | ✅ |
| `dkms add` 建立 `/var/lib/dkms/.../source` 符号链接，`build` 在 `/var/lib/dkms/.../build/` 编译 | 由 hook 触发，实测 `dkms status` 为 `installed` | ✅ |
| `dkms install` 结束时调用 `depmod` | 由 `dkms install` 保证 | ✅ |
| Secure Boot 场景需 MOK 签名 | 本机 `SecureBoot=0`、`CONFIG_MODULE_SIG_FORCE is not set`，无需 MOK；若用户在启用 Secure Boot 的机器上使用，需自行注册 MOK（见 [USAGE.md](USAGE.md) 注意事项） | ⚠️ 视环境而定 |

---

## 6. 已知边界与非阻塞现象

以下现象经审查不构成规范违背，但需如实记录：

1. **`pacman -Qkk linux` 报告 2 个 altered files**：DKMS 安装 `iwlwifi.ko.zst`、`iwlmvm.ko.zst` 到 `updates/dkms/` 时迁移了内核树中同名文件。这是 DKMS 覆盖同名模块的标准行为，内核升级时 `linux` 包恢复、dkms hook 重新覆盖，可自愈。
2. **DKMS 提示 `iwldvm.ko.zst` / `iwlmld.ko.zst` already installed (unversioned module)**：这两个模块二进制未受补丁影响，DKMS 跳过覆盖。本机 `CONFIG_MODVERSIONS is not set`，且 `force_mcc` 位于共享结构末尾、既有字段偏移不变，无 ABI 风险；AX210 走 `iwlmvm`，不加载这两个模块。
3. **源码基线版本绑定**：`pkgver=7.3.9` 与 `v7.3.9-arch1` 源码对应。DKMS 能随内核更新重编，前提是未来内核 iwlwifi 子系统内部 API 与本补丁兼容；若上游 API 发生破坏性变更，需要更新源码 tarball 与补丁并递增 `pkgver`/`pkgrel`。这是所有源码级 DKMS 包的共同边界，并非本包缺陷。

---

## 7. 延伸阅读

- 许可与许可说明：[LICENSE](../LICENSE)
- 系统环境要求与 ABI 风险详析：[SYSTEM_REQUIREMENTS.md](SYSTEM_REQUIREMENTS.md)
- 设计决策与方案选型：[DESIGN.md](DESIGN.md)
- 开发维护与编码规范：[DEVELOPMENT.md](DEVELOPMENT.md)
- AUR 提交、`.SRCINFO` 一致性与内核升级维护 SOP：[AUR_MAINTENANCE.md](AUR_MAINTENANCE.md)

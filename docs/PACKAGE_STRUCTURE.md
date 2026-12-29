# 目录结构、PKGBUILD 逻辑与 DKMS 自动重编原理

[English](PACKAGE_STRUCTURE.en.md) | [返回总览](../README.md)

本文档说明仓库目录结构、每个文件的用途、`PKGBUILD` 逐段逻辑，以及"pacman 可管理 + 随内核更新自动重编重安装"的完整原理。

---

## 1. 仓库目录结构

```
iwlwifi-force-mcc-dkms/
├── README.md / README.en.md        # 中英文总览与导航
├── LICENSE                         # GPL-2.0 全文 + 双语许可说明
├── CHANGELOG.md / .en.md           # 变更日志
├── INSTALL.md / .en.md             # 安装说明（非 pacman .install 脚本）
├── PKGBUILD                        # Arch 打包脚本，makepkg 的入口
├── dkms.conf                       # DKMS 构建配置，含 @PKGVER@ 占位符
├── force-mcc.patch                 # 对 iwlwifi 源码的核心补丁（3 个文件）
├── iwlwifi-force-mcc.conf          # /etc/modprobe.d/ 配置模板（默认注释）
├── iwlwifi-src-7.3.9-arch1.tar.zst # 洁净源码 tarball（含 drivers/.../iwlwifi）
├── .gitignore                      # 排除构建产物与本地内核开发树
├── Subpro/AUR/                     # AUR 提交专用构建文件（PKGBUILD/.SRCINFO/LICENSE）
├── docs/                           # 中英文专题文档（11 个主题）
│   ├── ARCHITECTURE.md / .en.md
│   ├── DESIGN.md / .en.md
│   ├── PACKAGE_STRUCTURE.md / .en.md
│   ├── ARCH_COMPLIANCE.md / .en.md
│   ├── USAGE.md / .en.md
│   ├── TROUBLESHOOTING.md / .en.md
│   ├── DEVELOPMENT.md / .en.md
│   ├── TESTING.md / .en.md
│   ├── SYSTEM_REQUIREMENTS.md / .en.md
│   ├── CREDITS.md / .en.md
│   └── AUR_MAINTENANCE.md / .en.md
└── examples/                       # 示例配置、校验脚本、验证样例
    ├── README.md / .en.md
    ├── iwlwifi-force-mcc.conf.example
    ├── verify-force-mcc.sh
    ├── verify-aur-srcinfo.sh
    └── iw-reg-get-verify.example.txt
```

### 1.1 文件用途一览

| 文件 | 用途 | 是否入库 |
|---|---|---|
| `README.md` / `.en.md` | 项目总览、特色、原理速览与文档索引 | 是 |
| `LICENSE` | GPL-2.0 全文与双语许可说明 | 是 |
| `CHANGELOG.md` / `.en.md` | 版本变更记录 | 是 |
| `INSTALL.md` / `.en.md` | 安装指南文档（非 pacman `.install` 脚本） | 是 |
| `PKGBUILD` | 定义包元数据、校验和、`prepare()` 打补丁、`package()` 布局 | 是 |
| `dkms.conf` | 定义 DKMS 模块名、源码位置、安装目标位置、`AUTOINSTALL` | 是 |
| `force-mcc.patch` | 向内核 iwlwifi 源码注入 `force_mcc` 参数与处理逻辑 | 是 |
| `iwlwifi-force-mcc.conf` | 安装为 `/etc/modprobe.d/iwlwifi-force-mcc.conf`，附 CN 示例，默认不启用 | 是 |
| `iwlwifi-src-7.3.9-arch1.tar.zst` | 与 `v7.3.9-arch1` 对应的洁净 `drivers/net/wireless/intel/iwlwifi` 源码 | 是 |
| `Subpro/AUR/` | AUR 专用构建文件（`PKGBUILD`/`.SRCINFO`/`LICENSE`），`_tag` 与 `pkgver`/`pkgrel` 解耦 | 是 |
| `docs/` | 中英双语专题文档（功能、设计、打包、规范、使用、排障、开发、测试、系统要求、致谢、AUR 维护） | 是 |
| `examples/` | modprobe 配置示例、运行校验脚本、AUR 元数据校验脚本、`iw reg get` 验证样例 | 是 |
| `linux-src/` | 本地 sparse 方式克隆的 `archlinux/linux` 开发树，仅用于生成上面的 tarball 与本地编译验证 | **否**（`.gitignore` 排除） |
| `*.pkg.tar.zst` | `makepkg` 产出的本地安装包 | **否**（`.gitignore` 排除） |
| `src/`、`pkg/` | `makepkg` 的临时解包/打包目录 | **否**（`.gitignore` 排除） |

### 1.2 源码 tarball 的生成方式

为保证与本机 `7.3.9-arch1-1` 内核精确匹配，源码取自 `archlinux/linux` 的 `v7.3.9-arch1` 标签，以 sparse checkout 仅拉取 `drivers/net/wireless/intel/iwlwifi`：

```bash
git clone --depth 1 --branch v7.3.9-arch1 --filter=blob:none --sparse \
  https://github.com/archlinux/linux.git linux-src
cd linux-src
git sparse-checkout set drivers/net/wireless/intel/iwlwifi
# 确认树为 pristine（无编译残留）后打包：
tar --zstd -cf ../iwlwifi-src-7.3.9-arch1.tar.zst drivers/net/wireless/intel/iwlwifi
```

tarball 顶层即为 `drivers/`，不含单一根文件夹；因此 `PKGBUILD` 的 `prepare()` 与 `package()` 直接在 `$srcdir` 下操作 `drivers/net/wireless/intel/iwlwifi`，无需 `cd` 进入子目录。

---

## 2. PKGBUILD 逐段逻辑

```bash
# Maintainer: WorkBuddy <local-build>
_pkgname=iwlwifi-force-mcc
pkgname=${_pkgname}-dkms
pkgver=7.3.9
pkgrel=1
pkgdesc='Intel iwlwifi driver with force_mcc module parameter to set firmware LAR country code for 5 GHz AP'
arch=('x86_64')
url='https://github.com/archlinux/linux'
license=('GPL-2.0-only OR BSD-3-Clause')
depends=('dkms')
conflicts=('iwlwifi-lar-disable-dkms')
source=(
  'iwlwifi-src-7.3.9-arch1.tar.zst'
  'force-mcc.patch'
  'dkms.conf'
  'iwlwifi-force-mcc.conf'
)
sha256sums=(
  '1c277c904203537c07137729866815619b6d7d302769059dcc22e56802c8dfb1'
  '4a593d8d721eafb3e56af1db6aff0daee00d0fa19e3626455e39f5e794542ac9'
  '91eeec4050d96713a6bab15746edf246c8a8317b10ff50bba23d7484f7d6ac1f'
  '3cacb13da15952184ee051f2d21a0aeddfc697129a406175abc2544a92037ee2'
)
backup=('etc/modprobe.d/iwlwifi-force-mcc.conf')
options=('!strip')

prepare() {
  patch -Np1 -i "${srcdir}/force-mcc.patch"
}

package() {
  install -Dm644 dkms.conf "${pkgdir}/usr/src/${_pkgname}-${pkgver}/dkms.conf"
  sed -e "s/@PKGVER@/${pkgver}/g" -i "${pkgdir}/usr/src/${_pkgname}-${pkgver}/dkms.conf"
  cp -rT drivers/net/wireless/intel/iwlwifi "${pkgdir}/usr/src/${_pkgname}-${pkgver}/"
  install -Dm644 iwlwifi-force-mcc.conf "${pkgdir}/etc/modprobe.d/iwlwifi-force-mcc.conf"
}
```

### 2.1 元数据说明

| 字段 | 值 | 理由 |
|---|---|---|
| `_pkgname` / `pkgname` | `iwlwifi-force-mcc` / `${_pkgname}-dkms` | 遵循 DKMS 包命名规范：原包名追加 `-dkms` |
| `pkgver` | `7.3.9` | 与源码基线 `v7.3.9-arch1`、DKMS `PACKAGE_VERSION` 一致 |
| `pkgrel` | `1` | 打包修订号，调整 PKGBUILD/补丁时递增 |
| `arch` | `x86_64` | 本机与 Arch 官方内核架构 |
| `license` | `GPL-2.0-only OR BSD-3-Clause` | 与内核源码许可一致 |
| `depends` | `('dkms')` | 仅依赖 `dkms`；**不**显式依赖 `linux-headers`（见 §3.2） |
| `conflicts` | `('iwlwifi-lar-disable-dkms')` | 与同类覆盖 `iwlwifi` 的 LAR DKMS 包互斥，避免两个方案同时安装导致模块互相覆盖（AUR 规范建议） |
| `backup` | `('etc/modprobe.d/iwlwifi-force-mcc.conf')` | 包升级时保留用户对国家码的修改（新版本配置另存为 `.pacnew`），卸载时保留为 `.pacsave`，不被直接覆盖 |
| `options` | `('!strip')` | 不对包内文件做 strip（源码包，实际模块由 DKMS 后续编译） |

### 2.2 `prepare()` — 打补丁

`makepkg` 将 `source` 中的 4 个文件放入 `$srcdir` 并解压 tarball，得到 `$srcdir/drivers/net/wireless/intel/iwlwifi/`。`patch -Np1 -i "${srcdir}/force-mcc.patch"` 中的 `-p1` 剥离补丁路径首段 `a/`、`b/`，`-N` 防止重复应用。补丁只修改该目录内的 3 个文件，故直接在 `$srcdir` 执行即可命中。

### 2.3 `package()` — 布局

1. `install -Dm644 dkms.conf "${pkgdir}/usr/src/${_pkgname}-${pkgver}/dkms.conf"`：按 DKMS 规范将配置安装到 `/usr/src/PACKAGE_NAME-PACKAGE_VERSION`。
2. `sed` 将 `dkms.conf` 中 `@PKGVER@` 替换为 `${pkgver}`（即 `7.3.9`），使 `PACKAGE_VERSION` 与目录名一致。
3. `cp -rT drivers/net/wireless/intel/iwlwifi "${pkgdir}/usr/src/${_pkgname}-${pkgver}/"`：`-T` 将源目录**内容**平铺复制到目标目录（而非复制出一个 `iwlwifi` 子目录），使 `dkms.conf` 与 `Makefile`、`mvm/` 等处于同一层。
4. `install -Dm644 iwlwifi-force-mcc.conf "${pkgdir}/etc/modprobe.d/iwlwifi-force-mcc.conf"`：安装 modprobe 配置模板。

> `build()` 未定义：DKMS 包不在此阶段编译内核模块，编译推迟到安装/内核升级时由 DKMS 针对目标内核执行（符合 DKMS package guidelines "There is no need to build the kernel module's sources"）。

---

## 3. DKMS 配置与自动重编重安装原理

### 3.1 `dkms.conf`

```conf
PACKAGE_NAME="iwlwifi-force-mcc"
PACKAGE_VERSION="@PKGVER@"

BUILT_MODULE_NAME[0]="iwlwifi"
BUILT_MODULE_NAME[1]="iwldvm"
BUILT_MODULE_NAME[2]="iwlmvm"
BUILT_MODULE_NAME[3]="iwlmld"

BUILT_MODULE_LOCATION[0]=""
BUILT_MODULE_LOCATION[1]="dvm/"
BUILT_MODULE_LOCATION[2]="mvm/"
BUILT_MODULE_LOCATION[3]="mld/"

DEST_MODULE_LOCATION[0]="/updates"
DEST_MODULE_LOCATION[1]="/updates"
DEST_MODULE_LOCATION[2]="/updates"
DEST_MODULE_LOCATION[3]="/updates"

AUTOINSTALL="yes"
```

- `PACKAGE_NAME` 与 `PACKAGE_VERSION` 共同决定源码目录 `/usr/src/iwlwifi-force-mcc-7.3.9` 与 DKMS 树标识。
- 4 个 `BUILT_MODULE_NAME` 覆盖 `iwlwifi` 及其三个 opmode 模块，源码位于 `BUILT_MODULE_LOCATION` 对应子目录。
- `DEST_MODULE_LOCATION="/updates"`：模块最终安装到 `/lib/modules/<kver>/updates/dkms/`。按 Kernel module package guidelines，覆盖同名内核模块应置于 `/lib/modules/X.Y.Z-arch1-1/updates`，`depmod` 运行时该目录优先级高于内核内置目录，从而在不与 `linux` 包产生文件冲突的前提下实现覆盖。
- `AUTOINSTALL="yes"`：允许 `dkms autoinstall` 将该模块自动安装到新内核。

### 3.2 为什么 `depends` 不含 `linux-headers`

DKMS package guidelines 明确规定：`dkms` 包已将各 `linux-headers` 列为可选依赖（optdepends），且每个内核包有对应的头文件包；在 `-dkms` 包中显式依赖 `linux-headers` 既冗余又限制用户。**但用户构建模块时必须已安装与当前内核匹配的 `linux-headers`**，否则 DKMS 无法编译（见 [USAGE.md](USAGE.md) 前置条件）。

### 3.3 安装与内核升级的完整链路

```
pacman -U iwlwifi-force-mcc-dkms-*.pkg.tar.zst
   │
   ├─ 解包到 /usr/src/iwlwifi-force-mcc-7.3.9/、/etc/modprobe.d/
   │
   └─ 触发 dkms 提供的 pacman hook（PostTransaction）
        Exec = /usr/share/libalpm/scripts/dkms install
        └─ dkms add    : 建立 /var/lib/dkms/iwlwifi-force-mcc/7.3.9/source
                          → /usr/src/iwlwifi-force-mcc-7.3.9 符号链接
        └─ dkms build  : 用当前内核 headers 在 /var/lib/dkms/.../build/ 编译
        └─ dkms install: 安装到 /lib/modules/<kver>/updates/dkms/
                          并调用 depmod（确保模块依赖与优先级生效）
        └─ 触发 initramfs 自动重建（Arch 的 mkinitcpio hook）
```

内核升级时：

```
pacman -Syu 升级 linux 与 linux-headers
   │
   ├─ 70-dkms-upgrade.hook (PreTransaction):
   │     Exec = /usr/share/libalpm/scripts/dkms -D remove
   │     移除旧内核对应的 DKMS 构建/安装
   │
   └─ 70-dkms-install.hook (PostTransaction):
         Trigger 匹配 usr/src/*/dkms.conf、
                  usr/lib/modules/*/build/include/、
                  usr/lib/modules/*/modules.order
         Exec = /usr/share/libalpm/scripts/dkms install
         对新内核重新 add → build → install → depmod
```

三个 hook 由 `dkms` 包提供，位于 `/usr/share/libalpm/hooks/`：

| Hook | 时机 | 作用 |
|---|---|---|
| `70-dkms-upgrade.hook` | PreTransaction | 升级前移除旧内核的 DKMS 模块 |
| `70-dkms-install.hook` | PostTransaction | 安装/升级后为新内核编译并安装 DKMS 模块 |
| `71-dkms-remove.hook` | PreTransaction | 卸载时移除 DKMS 模块 |

依据 `alpm-hooks(5)`：hook 由 `[Trigger]`（Operation/Type/Target）与 `[Action]`（When/Exec/Depends/NeedsTargets）组成，文件名以 `.hook` 结尾，按字母序执行，`PostTransaction` 仅在事务成功完成后运行。按 DKMS package guidelines，**不得在 `.install` 中调用 `dkms`，也不得用 `.install` 加载/卸载模块**——全部交给上述 hook，因此本包没有 `.install` 文件。

### 3.4 安装后的系统文件归属

| 路径 | 归属 |
|---|---|
| `/usr/src/iwlwifi-force-mcc-7.3.9/`（源码与 `dkms.conf`） | `iwlwifi-force-mcc-dkms` 包 |
| `/etc/modprobe.d/iwlwifi-force-mcc.conf` | `iwlwifi-force-mcc-dkms` 包（`backup`） |
| `/var/lib/dkms/iwlwifi-force-mcc/7.3.9/` | DKMS 运行时构建树 |
| `/lib/modules/<kver>/updates/dkms/iwlwifi.ko.zst` 等 | DKMS 安装产物（覆盖内核同名模块） |

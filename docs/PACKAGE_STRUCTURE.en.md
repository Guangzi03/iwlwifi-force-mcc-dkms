# Directory Structure, PKGBUILD Logic & DKMS Auto-Rebuild

[简体中文](PACKAGE_STRUCTURE.md) | [Overview](../README.en.md)

This document describes the repository layout, the purpose of each file, the line-by-line `PKGBUILD` logic, and the complete mechanism behind "pacman-managed + automatically rebuilt/reinstalled on kernel updates".

---

## 1. Repository Structure

```
iwlwifi-force-mcc-dkms/
├── README.md / README.en.md        # bilingual overview & navigation
├── LICENSE                         # GPL-2.0 full text + bilingual notice
├── CHANGELOG.md / .en.md           # changelog
├── INSTALL.md / .en.md             # installation guide (not a pacman .install script)
├── PKGBUILD                        # Arch build script, makepkg entry
├── dkms.conf                       # DKMS config with @PKGVER@ placeholder
├── force-mcc.patch                 # core patch to iwlwifi sources (3 files)
├── iwlwifi-force-mcc.conf          # /etc/modprobe.d/ config template (commented)
├── iwlwifi-src-7.3.9-arch1.tar.zst # clean source tarball (drivers/.../iwlwifi)
├── .gitignore                      # excludes build artifacts and local kernel tree
├── Subpro/AUR/                     # AUR-only build files (PKGBUILD/.SRCINFO/LICENSE)
├── docs/                           # bilingual topic docs (11 topics)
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
└── examples/                       # configs, verification script, sample output
    ├── README.md / .en.md
    ├── iwlwifi-force-mcc.conf.example
    ├── verify-force-mcc.sh
    ├── verify-aur-srcinfo.sh
    └── iw-reg-get-verify.example.txt
```

### 1.1 File Purposes

| File | Purpose | Tracked |
|---|---|---|
| `README.md` / `.en.md` | Overview, features, principle at a glance, documentation index | Yes |
| `LICENSE` | GPL-2.0 full text and bilingual license notice | Yes |
| `CHANGELOG.md` / `.en.md` | Version changelog | Yes |
| `INSTALL.md` / `.en.md` | Installation guide document (not a pacman `.install` script) | Yes |
| `PKGBUILD` | Package metadata, checksums, `prepare()` patching, `package()` layout | Yes |
| `dkms.conf` | DKMS module names, source locations, install target, `AUTOINSTALL` | Yes |
| `force-mcc.patch` | Injects the `force_mcc` parameter and handling into iwlwifi sources | Yes |
| `iwlwifi-force-mcc.conf` | Installed as `/etc/modprobe.d/iwlwifi-force-mcc.conf`, CN example, disabled by default | Yes |
| `iwlwifi-src-7.3.9-arch1.tar.zst` | Clean `drivers/net/wireless/intel/iwlwifi` source matching `v7.3.9-arch1` | Yes |
| `Subpro/AUR/` | AUR-only build files (`PKGBUILD`/`.SRCINFO`/`LICENSE`), `_tag` decoupled from `pkgver`/`pkgrel` | Yes |
| `docs/` | Bilingual topic docs (architecture, design, packaging, compliance, usage, troubleshooting, development, testing, system requirements, credits, AUR maintenance) | Yes |
| `examples/` | modprobe config example, runtime check script, AUR metadata checker, `iw reg get` sample output | Yes |
| `linux-src/` | Local sparse `archlinux/linux` checkout used to produce the tarball and for local build verification | **No** (`.gitignore`) |
| `*.pkg.tar.zst` | `makepkg` output packages | **No** (`.gitignore`) |
| `src/`, `pkg/` | `makepkg` temporary unpack/package directories | **No** (`.gitignore`) |

### 1.2 Producing the Source Tarball

To match the host kernel `7.3.9-arch1-1` exactly, sources come from tag `v7.3.9-arch1` of `archlinux/linux` via sparse checkout of `drivers/net/wireless/intel/iwlwifi`:

```bash
git clone --depth 1 --branch v7.3.9-arch1 --filter=blob:none --sparse \
  https://github.com/archlinux/linux.git linux-src
cd linux-src
git sparse-checkout set drivers/net/wireless/intel/iwlwifi
# Once the tree is pristine (no build leftovers):
tar --zstd -cf ../iwlwifi-src-7.3.9-arch1.tar.zst drivers/net/wireless/intel/iwlwifi
```

The tarball's top level is `drivers/` with no single root folder; therefore `prepare()` and `package()` operate directly on `drivers/net/wireless/intel/iwlwifi` under `$srcdir` without `cd`-ing into a subdirectory.

---

## 2. PKGBUILD Line-by-Line Logic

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

### 2.1 Metadata

| Field | Value | Rationale |
|---|---|---|
| `_pkgname` / `pkgname` | `iwlwifi-force-mcc` / `${_pkgname}-dkms` | DKMS package naming: append `-dkms` |
| `pkgver` | `7.3.9` | Matches source baseline `v7.3.9-arch1` and DKMS `PACKAGE_VERSION` |
| `pkgrel` | `1` | Package release; increment when changing PKGBUILD/patch |
| `arch` | `x86_64` | Host and Arch official kernel architecture |
| `license` | `GPL-2.0-only OR BSD-3-Clause` | Matches kernel source licenses |
| `depends` | `('dkms')` | Only `dkms`; **no** explicit `linux-headers` (see §3.2) |
| `conflicts` | `('iwlwifi-lar-disable-dkms')` | Mutually exclusive with the competing LAR DKMS package that also overrides `iwlwifi`, preventing module clashes when both are installed (recommended by AUR guidelines) |
| `backup` | `('etc/modprobe.d/iwlwifi-force-mcc.conf')` | Preserves user edits to the country code on package upgrade (new version stored as `.pacnew`) and as `.pacsave` on removal, instead of overwriting |
| `options` | `('!strip')` | No stripping of package contents (source package; actual modules built later by DKMS) |

### 2.2 `prepare()` — Patching

`makepkg` places the 4 `source` files in `$srcdir` and extracts the tarball to `$srcdir/drivers/net/wireless/intel/iwlwifi/`. In `patch -Np1 -i "${srcdir}/force-mcc.patch"`, `-p1` strips the leading `a/`/`b/` path component and `-N` prevents double application. The patch touches only 3 files in that directory, so running directly in `$srcdir` hits the targets.

### 2.3 `package()` — Layout

1. `install -Dm644 dkms.conf "${pkgdir}/usr/src/${_pkgname}-${pkgver}/dkms.conf"`: per DKMS guidelines, installs the config to `/usr/src/PACKAGE_NAME-PACKAGE_VERSION`.
2. `sed` replaces `@PKGVER@` with `${pkgver}` (`7.3.9`) so `PACKAGE_VERSION` matches the directory name.
3. `cp -rT drivers/net/wireless/intel/iwlwifi "${pkgdir}/usr/src/${_pkgname}-${pkgver}/"`: `-T` flattens the **contents** of the source directory into the target (rather than creating an `iwlwifi` subdirectory), so `dkms.conf`, `Makefile`, `mvm/`, etc. sit at the same level.
4. `install -Dm644 iwlwifi-force-mcc.conf "${pkgdir}/etc/modprobe.d/iwlwifi-force-mcc.conf"`: installs the modprobe config template.

> No `build()` is defined: a DKMS package does not compile kernel modules at this stage; compilation is deferred to install/kernel-upgrade time against the target kernel (per DKMS package guidelines: "There is no need to build the kernel module's sources").

---

## 3. DKMS Config & Auto-Rebuild Principle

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

- `PACKAGE_NAME` + `PACKAGE_VERSION` determine `/usr/src/iwlwifi-force-mcc-7.3.9` and the DKMS tree identity.
- The 4 `BUILT_MODULE_NAME` entries cover `iwlwifi` and its three opmode modules, sourced from the corresponding `BUILT_MODULE_LOCATION` subdirectories.
- `DEST_MODULE_LOCATION="/updates"`: modules install to `/lib/modules/<kver>/updates/dkms/`. Per Kernel module package guidelines, modules overriding in-tree ones belong under `/lib/modules/X.Y.Z-arch1-1/updates`, which `depmod` prioritizes — achieving the override without file conflicts with the `linux` package.
- `AUTOINSTALL="yes"`: allows `dkms autoinstall` to install the module onto new kernels automatically.

### 3.2 Why `depends` Excludes `linux-headers`

DKMS package guidelines explicitly state: `dkms` already lists the various `linux-headers` as optional dependencies and each kernel package has a matching header package; adding `linux-headers` to a `-dkms` PKGBUILD is redundant and restrictive. **However, the matching `linux-headers` must be installed when building the module**, otherwise DKMS cannot compile (see [USAGE.en.md](USAGE.en.md) prerequisites).

### 3.3 Install & Kernel-Upgrade Chain

```
pacman -U iwlwifi-force-mcc-dkms-*.pkg.tar.zst
   │
   ├─ unpacks to /usr/src/iwlwifi-force-mcc-7.3.9/, /etc/modprobe.d/
   │
   └─ triggers dkms pacman hook (PostTransaction)
        Exec = /usr/share/libalpm/scripts/dkms install
        └─ dkms add    : symlink /var/lib/dkms/iwlwifi-force-mcc/7.3.9/source
                          → /usr/src/iwlwifi-force-mcc-7.3.9
        └─ dkms build  : builds with current kernel headers in /var/lib/dkms/.../build/
        └─ dkms install: installs to /lib/modules/<kver>/updates/dkms/
                          and calls depmod
        └─ triggers initramfs auto-regeneration (Arch mkinitcpio hook)
```

On kernel upgrade:

```
pacman -Syu upgrades linux and linux-headers
   │
   ├─ 70-dkms-upgrade.hook (PreTransaction):
   │     Exec = /usr/share/libalpm/scripts/dkms -D remove
   │     removes DKMS builds installed for the old kernel
   │
   └─ 70-dkms-install.hook (PostTransaction):
         Trigger matches usr/src/*/dkms.conf,
                  usr/lib/modules/*/build/include/,
                  usr/lib/modules/*/modules.order
         Exec = /usr/share/libalpm/scripts/dkms install
         re-runs add → build → install → depmod for the new kernel
```

Three hooks are provided by the `dkms` package in `/usr/share/libalpm/hooks/`:

| Hook | When | Purpose |
|---|---|---|
| `70-dkms-upgrade.hook` | PreTransaction | Remove old-kernel DKMS modules before upgrade |
| `70-dkms-install.hook` | PostTransaction | Build & install DKMS modules for the new kernel |
| `71-dkms-remove.hook` | PreTransaction | Remove DKMS modules on uninstall |

Per `alpm-hooks(5)`: hooks consist of `[Trigger]` (Operation/Type/Target) and `[Action]` (When/Exec/Depends/NeedsTargets), files must end in `.hook`, run in alphabetical order, and `PostTransaction` runs only after a successful transaction. Per DKMS package guidelines, **do not call `dkms` in `.install` and do not load/unload modules there** — all of it is handled by the `dkms` hooks, so this package has no `.install` file.

### 3.4 Post-Install File Ownership

| Path | Owner |
|---|---|
| `/usr/src/iwlwifi-force-mcc-7.3.9/` (source & `dkms.conf`) | `iwlwifi-force-mcc-dkms` package |
| `/etc/modprobe.d/iwlwifi-force-mcc.conf` | `iwlwifi-force-mcc-dkms` package (`backup`) |
| `/var/lib/dkms/iwlwifi-force-mcc/7.3.9/` | DKMS runtime build tree |
| `/lib/modules/<kver>/updates/dkms/iwlwifi.ko.zst`, etc. | DKMS-installed modules (overriding in-tree modules) |

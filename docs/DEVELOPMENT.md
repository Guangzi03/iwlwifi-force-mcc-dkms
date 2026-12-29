# 开发文档

[English](DEVELOPMENT.en.md) | [返回总览](../README.md)

本文档面向维护者与贡献者，说明编译环境准备、源码树管理、本地构建与测试流程、补丁迭代及编码规范。测试方案与验证标准见 [TESTING.md](TESTING.md)。

---

## 1. 编译环境准备

```bash
sudo pacman -S --needed base-devel dkms linux-headers git patch zstd
# 可选：pacman-contrib 提供 updpkgsums（用于刷新 PKGBUILD 校验和）
```

- `base-devel`：`make`、`gcc`、`patch`、`sed` 等；
- `dkms`：动态内核模块框架与 pacman hook；
- `linux-headers`：与当前内核匹配的头文件（`/usr/lib/modules/$(uname -r)/build`）；
- `zstd`：打包/解包 `.tar.zst` 与 `.pkg.tar.zst`；
- `pacman-contrib`（可选）：提供 `updpkgsums`，无此工具时可用 `sha256sum` 手动回填；
- 若内核为 clang/LLVM 构建，另装 `clang llvm lld` 并使用 `LLVM=1`。

确认内核与工具链：

```bash
uname -r
zcat /proc/config.gz | grep -E 'CC_VERSION_TEXT|MODVERSIONS|MODULE_SIG_FORCE'
ls -d /usr/lib/modules/$(uname -r)/build
```

---

## 2. 源码树与 tarball 管理

仓库自带 `iwlwifi-src-7.3.9-arch1.tar.zst`（洁净源码，顶层为 `drivers/`）。若需针对新内核版本更新源码基线：

```bash
# 例：克隆与uname -r匹配的 archlinux/linux 标签（sparse 拉取 iwlwifi）
git clone --depth 1 --branch v7.3.9-arch1 --filter=blob:none --sparse \
  https://github.com/archlinux/linux.git linux-src
cd linux-src
git sparse-checkout set drivers/net/wireless/intel/iwlwifi

# 在 linux-src 内核根目录打补丁并本地编译验证（见 §3）
patch -Np1 -i ../force-mcc.patch

# 恢复 pristine 后重新生成 tarball（务必无 .cmd/.o/.ko 残留）
git clean -fdx drivers/net/wireless/intel/iwlwifi
git checkout -- drivers/net/wireless/intel/iwlwifi
tar --zstd -cf ../iwlwifi-src-7.3.9-arch1.tar.zst drivers/net/wireless/intel/iwlwifi
```

`linux-src/` 已由 `.gitignore` 排除，不入库。

---

## 3. 本地编译验证流程

在打过补丁的内核源码根 `linux-src/` 下，针对当前运行内核的 build 树做目标编译验证（比编全模块更快，也能避开批量构建的环境限制）：

```bash
cd linux-src
KDIR=/usr/lib/modules/$(uname -r)/build
make -C "$KDIR" M=$PWD/drivers/net/wireless/intel/iwlwifi iwl-drv.o mvm/nvm.o
```

- 关注零 error、零 warning；若内核为 LLVM 构建加 `LLVM=1`。
- 完整模块构建：`make -C "$KDIR" M=$PWD/drivers/net/wireless/intel/iwlwifi modules`。

---

## 4. 打包与安装流程

```bash
# 1. 修改 force-mcc.patch / PKGBUILD / dkms.conf 后更新 SHA
sha256sum iwlwifi-src-7.3.9-arch1.tar.zst force-mcc.patch dkms.conf iwlwifi-force-mcc.conf
# 将输出回填 PKGBUILD 的 sha256sums（若已装 pacman-contrib 可用 updpkgsums 自动完成）

# 2. 非 root 构建
makepkg -f --clean

# 3. 检查包内容洁净性（应无 .cmd/.o/.ko/.mod 残留、无 /usr/local）
tar --zstd -tvf iwlwifi-force-mcc-dkms-*.pkg.tar.zst | grep -E '\.(cmd|o|ko|mod)$' || echo clean

# 4. 安装（DKMS hook 自动 add/build/install/depmod）
sudo pacman -U --noconfirm iwlwifi-force-mcc-dkms-*.pkg.tar.zst

# 5. 检查 DKMS 与参数
dkms status
modinfo -F parm iwlwifi | grep force_mcc
```

修改补丁或 PKGBUILD 后应递增 `pkgrel` 并在 [CHANGELOG.md](../CHANGELOG.md) 记录。

---

## 5. 编码规范（必须遵守）

为便于 clangd / C/C++ IntelliSense 引用与长期维护，补丁代码须遵守：

| 约定 | 要求 | 示例 |
|---|---|---|
| Doxygen 注释 | 结构体字段、宏、函数均写 `@brief` / `@param[in]` / `@return` / `@note` | 见 `force-mcc.patch` 中 `iwl_mvm_apply_forced_mcc()` |
| 英文全拼变量名 | 尽量全拼；过长可用简称但须 Doxygen 注明 | `forced_country_code`、`regulatory_domain`、`apply_status` |
| 模块化 | 独立功能抽为 `static` 辅助函数 | `iwl_mvm_apply_forced_mcc(struct iwl_mvm *mvm)` |
| 宏定义可调参数 | 后期可能调整的规则不硬编码，用宏并集中 | `IWLWIFI_FORCE_MCC_CODE_LENGTH`、`IWLWIFI_FORCE_MCC_SOURCE` |
| 稳健性 | 软降级（`void` + `IWL_WARN`），不返回错误阻断初始化 | 见 [DESIGN.md](DESIGN.md) D1 |

脚本/示例同样建议英文全拼变量名与清晰注释（见 `examples/verify-force-mcc.sh`）。

---

## 6. 测试流程

每次改动后按 [TESTING.md](TESTING.md) 执行：构建验证 → 打包洁净性 → 安装与 DKMS 状态 → 参数与 regdomain → 热点实测 → 内核升级模拟（如条件允许）。

---

## 7. 仓库维护建议

- 提交前运行 `sh examples/verify-force-mcc.sh` 与本文档 §3/§4 检查；
- 改动 AUR 元数据时，先 `makepkg --printsrcinfo > .SRCINFO`，再运行 `bash examples/verify-aur-srcinfo.sh --online`；AUR 提交、内核升级与 broken 处理流程见 [AUR_MAINTENANCE.md](AUR_MAINTENANCE.md)；
- 保持中英双语文档同步更新；
- 更新参考来源时同步 [CREDITS.md](CREDITS.md)；
- 内核基线、ABI 与合规说明变更时同步 [SYSTEM_REQUIREMENTS.md](SYSTEM_REQUIREMENTS.md)。

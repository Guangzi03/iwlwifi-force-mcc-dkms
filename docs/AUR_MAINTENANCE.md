# AUR 包维护指南（SOP）

[English](AUR_MAINTENANCE.en.md) | [返回总览](../README.md)

本文档面向本仓库的 AUR 维护者，说明 `Subpro/AUR/` 的构建文件结构、`.SRCINFO` 一致性铁律、内核升级与上游重构时的应对流程，以及 broken / out-of-date 处理办法。

---

## 1. AUR 构建文件

AUR 是**独立于 GitHub 的 git 仓库**，只接受 `master` 分支，仅需 3 个文件（位于本仓库 `Subpro/AUR/`）：

| 文件 | 作用 |
|---|---|
| `PKGBUILD` | AUR 版构建脚本；`source` 指向 GitHub 固定 tag 的 raw URL，`_tag` 与 `pkgver`/`pkgrel` 解耦 |
| `.SRCINFO` | 由 `makepkg --printsrcinfo` 生成；**AUR 以此为准**展示页面、依赖、版本与校验和 |
| `LICENSE` | AUR 要求附源码许可（GPL-2.0 全文 + 双语许可说明） |

> 源码 tarball、补丁与配置**不**放进 AUR 仓库，而是从 GitHub tag 下载；因此 AUR 仓库极小，且与 GitHub 单一真源保持一致。

### 1.1 `_tag` 与 `pkgver`/`pkgrel` 解耦

```bash
_tag='v7.3.9-1'
source=(
  "https://raw.githubusercontent.com/Guangzi03/iwlwifi-force-mcc-dkms/${_tag}/iwlwifi-src-7.3.9-arch1.tar.zst"
  ...
)
```

- **为什么**：若写成 `v${pkgver}-${pkgrel}`，则仅递增 `pkgrel`（例如改 `conflicts`、修文档或调打包逻辑）也会让 4 个 source URL 指向尚不存在的 tag，导致 AUR 构建全线 404。
- **规则**：`_tag` 只在**真正更换源码基线**（新内核 tarball 或新补丁）时才更新，且必须先在 GitHub 推送同名 tag。日常 `pkgrel` 递增不动 `_tag`。
- **校验**：`examples/verify-aur-srcinfo.sh` 会检查 `PKGBUILD` 中不得再出现 `v${pkgver}-${pkgrel}`。

---

## 2. `.SRCINFO` 一致性铁律（最重要）

**规则：AUR 以 `.SRCINFO` 为准。** 只要修改了 `PKGBUILD` 中任何元数据（`pkgver`、`pkgrel`、`pkgdesc`、`depends`、`conflicts`、`source`、`sha256sums`、`backup`、`options`、`arch`、`license`、`url`），**必须**立即重新生成并一并提交 `.SRCINFO`：

```bash
cd Subpro/AUR
makepkg --printsrcinfo > .SRCINFO
```

**触发场景**：改 `pkgver`/`pkgrel`、更新 source URL、刷新 `sha256sums`、增删 `conflicts`/`depends` 等，却忘记重生成 `.SRCINFO`。

**后果**：AUR 网页展示、依赖解析、冲突关系与版本信息和实际构建不一致；`yay` 用户可能遇到莫名的校验失败或依赖错误，且 AUR 审核/flag 时会被判为元数据不一致。

**自动化校验**：每次提交 AUR 文件前后运行（纯只读，无需 root）：

```bash
bash examples/verify-aur-srcinfo.sh          # 离线：.SRCINFO 一致性、tag 解耦、条目对齐
bash examples/verify-aur-srcinfo.sh --online # 另加：4 个 source URL 下载与 sha256 校验
```

脚本任一检查失败时返回非零退出码，可直接用于 CI 或 pre-commit 校验。

---

## 3. 内核大版本更新（补丁失效 / 需跟进）

本包是**源码级 DKMS 包**：DKMS 只保证「已打补丁的 iwlwifi 源码能针对新内核重编」，前提是内核 iwlwifi 子系统内部 API 与本补丁兼容。内核大版本升级时按以下清单逐项跟进：

1. **判断补丁是否仍适用**：用新内核对应的 `archlinux/linux` tag 获取新的 `drivers/net/wireless/intel/iwlwifi` 源码，试打 `force-mcc.patch`（`patch -Np1 --dry-run`）。
   - 补丁依赖的关键锚点：`module_param_named(nvm_file, ...)`（`iwl-drv.c`）、`struct iwl_mod_params`（`iwl-modparams.h`）、`iwl_mvm_init_mcc()` / `iwl_mvm_is_lar_supported()`（`mvm/nvm.c`）。
   - 行号偏移 `patch` 可自动容忍；**符号改名或上下文重构**会导致补丁失败。
2. **更新源码基线**：重新生成洁净 `iwlwifi-src-<新版本>-arch1.tar.zst`，更新 `force-mcc.patch`（如有必要）。
3. **更新 GitHub**：提交新 tarball / 补丁，推送新 tag（如 `v7.4.1-1`）。
4. **更新两版 PKGBUILD**：
   - 根 `PKGBUILD`：`pkgver` 随内核基线递增、`sha256sums` 刷新、`source` 文件名改为新 tarball。
   - `Subpro/AUR/PKGBUILD`：只更新 `_tag` 指向新 tag、`pkgver`、`sha256sums` 与 tarball 文件名；**`pkgrel` 重置为 1**（新 `pkgver` 的首个打包修订）。
5. **重新生成 `.SRCINFO`** 并运行 `bash examples/verify-aur-srcinfo.sh --online`。
6. **本地验证**：`makepkg -f`（纯净 `SRCDEST`）→ `pacman -U` 或 `dkms install` → `modinfo -F parm iwlwifi | grep force_mcc` → 启用国家码后 `iw reg get` 与 5GHz 热点实测。
7. **同步文档**：更新 `CHANGELOG`、`docs/SYSTEM_REQUIREMENTS.md` 的兼容矩阵与 `docs/ARCH_COMPLIANCE.md` 的版本绑定说明；双语同步。
8. **推送 AUR**：AUR 仓库 `git add/commit/push origin master`，并在 AUR 页面确认 `.SRCINFO` 展示正确。

> 若 `pkgver` 不变但仅改打包逻辑/补丁微调，则只递增 `pkgrel`（不更新 `_tag`、不重打 tag），刷新相应 `sha256sums` 并同步 `.SRCINFO`。

---

## 4. 上游重构 LAR / 补丁彻底失效

当 Intel 上游重构 `iwlwifi` 的 LAR/MCC 初始化路径，导致 `force_mcc` 方案不再可行（`patch` 无法合理移植，或固件不再接受 `MCC_UPDATE_CMD`）：

- **短期止损（标记 out-of-date / broken）**：
  - AUR 无专门的 `broken` 字段。维护者可在 AUR 包页面留言说明失效原因，或让用户在页面点 **Flag Out-of-Date**；
  - 可在 AUR 版 `PKGBUILD` 顶部加醒目的弃用告警 `warning 'This package is currently broken with kernel X.Y; see ...'`（不阻断安装，但清晰提示），并相应更新 `.SRCINFO` 之外的说明；
  - 若需彻底防止用户安装损坏包，可在 `prepare()` 中主动 `error 'Upstream LAR API changed; patch no longer applies'` 使构建 fail-fast——本包当前的 `patch -Np1` 在补丁不匹配时本来就会 fail-fast，不会静默产出坏包。
- **长期修复**：调研新的国家码注入方式（例如新版内核已提供官方 `iwlwifi` 监管域参数，或加固 `MCC_UPDATE_CMD` 的新接口），重做补丁并回到 §3 流程。

---

## 5. AUR 首次提交与日常推送

```bash
# 首次：AUR 账号与专用 SSH key（用 archlinux.org 账号登录 aur.archlinux.org → My Account 贴公钥）
ssh-keygen -f ~/.ssh/aur
cat ~/.ssh/aur.pub
# ~/.ssh/config 增加 Host aur.archlinux.org / IdentityFile ~/.ssh/aur / User aur

# 克隆 AUR 空仓库（AUR 只接受 master 分支）
git clone ssh://aur@aur.archlinux.org/iwlwifi-force-mcc-dkms.git
cp Subpro/AUR/{PKGBUILD,.SRCINFO,LICENSE} iwlwifi-force-mcc-dkms/
cd iwlwifi-force-mcc-dkms
makepkg -f                                # 构建自检
bash ../../examples/verify-aur-srcinfo.sh # 元数据自检（相对路径按实际调整）
git add PKGBUILD .SRCINFO LICENSE
git commit -m "Initial commit: iwlwifi-force-mcc-dkms 7.3.9-1"
git push -u origin master
```

日常更新：在 AUR 仓库目录改 `PKGBUILD` → `makepkg --printsrcinfo > .SRCINFO` → `makepkg -f` → `git add PKGBUILD .SRCINFO` → `git commit` → `git push origin master`。

---

## 6. 维护检查清单（每次发布前）

- [ ] `Subpro/AUR/PKGBUILD` 与根 `PKGBUILD` 的 `pkgver`、`conflicts`、`sha256sums`、`source` 基线一致（除 Maintainer / `url` / source 形式外的预期差异）
- [ ] `bash examples/verify-aur-srcinfo.sh --online` 全部 `[OK]`
- [ ] 纯净 `SRCDEST` 下 `makepkg -f` 成功，包内无 `.cmd`/`.o`/`.ko` 残留
- [ ] `CHANGELOG`、ABI/兼容性文档双语同步
- [ ] GitHub tag 与 `_tag` 对应且已推送
- [ ] AUR 仓库 `master` 分支已推送，页面 `.SRCINFO` 展示正确

---

## 7. 延伸阅读

- [AUR submission guidelines](https://wiki.archlinux.org/title/AUR_submission_guidelines)
- [.SRCINFO](https://wiki.archlinux.org/title/.SRCINFO)
- [DKMS package guidelines](https://wiki.archlinux.org/title/DKMS_package_guidelines)
- [SYSTEM_REQUIREMENTS.md](SYSTEM_REQUIREMENTS.md) — ABI 与内核兼容性风险
- [DEVELOPMENT.md](DEVELOPMENT.md) — 本地构建与编码规范

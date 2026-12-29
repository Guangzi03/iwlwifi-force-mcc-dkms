# 安装说明

[English](INSTALL.en.md) | [简体中文](README.md)

> **说明**：本文件是仓库的安装指南文档，**不是** pacman 的 `${pkgname}.install` 脚本。按 Arch DKMS 打包规范，本包刻意不提供 `.install` 脚本（不得在其中调用 `dkms` 或加载/卸载模块），全部自动化由 `dkms` 自带的 pacman hook 完成。详见 [docs/ARCH_COMPLIANCE.md](docs/ARCH_COMPLIANCE.md)。

本说明面向从源码构建并安装本包的用户。快速路径见 [README.md](README.md)，完整使用与验证见 [docs/USAGE.md](docs/USAGE.md)。

---

## 1. 系统环境要求

- Arch Linux（`x86_64`），内核与 `linux-headers` 版本匹配。
- 已安装 `base-devel` 与 `dkms`。
- Intel `iwlwifi` 支持的无线网卡（如 AX210），固件支持 LAR。
- 以**普通用户**运行 `makepkg`，安装步骤才提权。
- Secure Boot 若强制模块签名，需注册 MOK；ABI 与内核兼容性详见 [docs/SYSTEM_REQUIREMENTS.md](docs/SYSTEM_REQUIREMENTS.md)。

一键准备依赖（Arch）：

```bash
sudo pacman -S --needed base-devel dkms linux-headers
```

---

## 2. 获取源码

```bash
git clone <仓库地址> iwlwifi-force-mcc-dkms
cd iwlwifi-force-mcc-dkms
```

仓库自带 `iwlwifi-src-7.3.9-arch1.tar.zst` 与 `force-mcc.patch`，**无需联网下载内核源码**。

> 若您的内核版本不是 `7.3.9-arch1-1`，需要按目标内核重新生成源码 tarball，详见 [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)。

---

## 3. 构建与安装

```bash
makepkg -si
```

`-s` 自动补齐依赖，`-i` 构建后调用 `pacman -U` 安装。也可分步：

```bash
makepkg -f
sudo pacman -U --noconfirm iwlwifi-force-mcc-dkms-7.3.9-1-x86_64.pkg.tar.zst
```

安装期间 `dkms` 的 pacman hook 自动执行 `add → build → install → depmod` 并重建 initramfs。

---

## 4. 启用国家代码（可选，按当地法规）

默认不启用。编辑 `/etc/modprobe.d/iwlwifi-force-mcc.conf`，取消注释并填写所在国家/地区两位大写 ISO 3166 alpha-2 代码：

```bash
sudo nano /etc/modprobe.d/iwlwifi-force-mcc.conf
# options iwlwifi force_mcc=CN
```

配置模板与多地区示例见 [examples/iwlwifi-force-mcc.conf.example](examples/iwlwifi-force-mcc.conf.example)。

重载驱动使其生效：

```bash
sudo modprobe -r iwlmvm iwlwifi
sudo modprobe iwlwifi
# 如设备占用无法卸载，改执行 sudo reboot
```

---

## 5. 验证安装

```bash
sh examples/verify-force-mcc.sh          # 一键只读校验（推荐）
iw reg get                               # 目标 wiphy 应显示 country CN
cat /sys/module/iwlwifi/parameters/force_mcc
dkms status
```

预期输出样例见 [examples/iw-reg-get-verify.example.txt](examples/iw-reg-get-verify.example.txt)，完整验证标准见 [docs/TESTING.md](docs/TESTING.md)。

---

## 6. 卸载

```bash
sudo pacman -Rns iwlwifi-force-mcc-dkms
sudo modprobe -r iwlmvm iwlwifi && sudo modprobe iwlwifi   # 或 sudo reboot
```

`71-dkms-remove.hook` 会移除 DKMS 模块，内核原有驱动恢复生效。因 `backup` 声明，`/etc/modprobe.d/iwlwifi-force-mcc.conf` 可能保留为 `.pacsave`，可按需清理。

---

## 7. 后续维护

内核升级（`sudo pacman -Syu`）时，`dkms` hook 会自动为新内核重编重安装，无需手动操作；务必同步安装新内核对应的 `linux-headers`。详见 [docs/USAGE.md](docs/USAGE.md#7-内核升级后的行为) 与 [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md)。

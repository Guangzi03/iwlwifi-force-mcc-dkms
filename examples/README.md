# 示例目录

[English](README.en.md) | [返回总览](../README.md)

本目录提供可直接参考或复制的配置示例、校验脚本与验证样例输出。所有示例均为只读/模板性质，不会自行修改系统关键状态（`verify-force-mcc.sh` 完全只读）。

---

## 文件说明

| 文件 | 用途 |
|---|---|
| [`iwlwifi-force-mcc.conf.example`](iwlwifi-force-mcc.conf.example) | `/etc/modprobe.d/iwlwifi-force-mcc.conf` 多地区配置模板（CN/US/JP/DE 示例，默认全部注释） |
| [`verify-force-mcc.sh`](verify-force-mcc.sh) | 一键只读校验脚本：检查内核/头文件、DKMS 状态、模块来源、`force_mcc` 参数、监管域 |
| [`verify-aur-srcinfo.sh`](verify-aur-srcinfo.sh) | AUR 元数据一致性只读校验：`.SRCINFO` 与 `PKGBUILD` 一致、`_tag` 解耦、source/sha256sums 对齐；`--online` 可加联网校验 |
| [`iw-reg-get-verify.example.txt`](iw-reg-get-verify.example.txt) | 本机启用 `force_mcc=CN` 后的真实 `iw reg get` 输出样例及成功判定要点 |

---

## 使用示例

### 1. 配置国家码

```bash
sudo cp examples/iwlwifi-force-mcc.conf.example /etc/modprobe.d/iwlwifi-force-mcc.conf
sudo nano /etc/modprobe.d/iwlwifi-force-mcc.conf    # 取消注释所在国家/地区一行
sudo modprobe -r iwlmvm iwlwifi
sudo modprobe iwlwifi
```

### 2. 一键校验

```bash
sh examples/verify-force-mcc.sh
```

脚本为只读，无需 root，输出各项 `[OK]` / `[INFO]` 状态；完整通过标准见 [docs/TESTING.md](../docs/TESTING.md)。

### 3. 对照验证输出

```bash
iw reg get
```

将输出与 [`iw-reg-get-verify.example.txt`](iw-reg-get-verify.example.txt) 对照：目标 wiphy 应显示 `country CN`，5735–5835 MHz（149–165）无 `no IR`/`PASSIVE-SCAN`。

### 4. 校验 AUR 元数据一致性（维护者）

```bash
bash examples/verify-aur-srcinfo.sh           # 离线：.SRCINFO 一致性 / tag 解耦 / 条目对齐
bash examples/verify-aur-srcinfo.sh --online  # 另加 4 个 source URL 下载与 sha256 校验
```

AUR 以 `.SRCINFO` 为准；改过 `Subpro/AUR/PKGBUILD` 元数据后必须先 `makepkg --printsrcinfo > .SRCINFO` 再跑本脚本。详情见 [docs/AUR_MAINTENANCE.md](../docs/AUR_MAINTENANCE.md)。

> **合规提醒**：`force_mcc` 不是发射功率解锁工具，请仅填写所在国家/地区代码并使用当地授权信道（CN 下推荐 149–165）。

# Iris PC：LSPosed Manager 闪退修复

日期：2026-10-06。范围仅限 FydeOS PC Iris 实体机；VMware 项目、PC 内核和其他 Android 模块没有修改。AMD 未做实机验证。

## 现象与原因

Iris 上原有 LSPosed v2.0.3 (7716) 的管理器反复闪退，日志出现 `Unknown ISA`。重启后 Manager 包未注册到 Android PackageManager。VMware 项目已验证的修复经验是使用 LSPosed v2.0.1 (7639) 配套 Manager，并在 Zygisk Next 注入完成后调用 LSPosed 模块的 action 入口。

## 实际处理

1. 在目标机 stateful 分区保留原 LSPosed 模块、Manager 状态和 Zygisk Next 配置的回滚归档。归档仅保存在实体机，不放入资料包。
2. 通过 `ksud module install` 安装资料包中的 `LSPosed-v2.0.1-7639-release.zip`，先检查待重启模块版本、APK SHA-256、Zygisk Next 状态和原 Manager 状态，再重启一次。
3. 重启后等待 Zygisk Next 恢复注入。设备曾在启动后延迟约三分钟才恢复；最终状态为 `inject_state:1`、`modules_with_issue:0`，且 LSPosed 出现在 64 位和 32 位模块列表中。未改变 `memory_type=1` 或其他 Zygisk Next 设置。
4. 安装模块内随附的 `org.lsposed.manager` APK。Manager version code 为 7639，安装 APK 与模块内 APK 的 SHA-256 均为 `55074c31d27d3147986d2458a994daaf9ea1035525eebbcd52f8db3748c0ae89`。随后调用 `/data/adb/modules/zygisk_lsposed/action.sh`。
5. 约 10:19（北京时间）实机输出确认 `lspd` 存活，Manager 的 `ComposeActivity` 已显示，LSPosed framework 记录 `Loaded manager`。用户随后确认 Manager 已成功打开。约 10:27 的只读检查再次确认 LSPosed v2.0.1、Manager APK 与模块 APK 匹配、Zygisk Next 注入正常及 `lspd` 存活。

Manager 后来不在前台是因为用户离开了该界面；验证脚本只检查 Manager 安装身份、注入状态和 `lspd`，不会要求应用一直保持前台。ReSukiSU Manager appid `10054` 与 LSPosed Manager Android UID `10053` 是不同应用的标识，不应互相代填。

此次只替换 LSPosed Android 模块并安装其配套管理器。Zygisk Next 1.5.0 (843) 及其配置、RescueBrick、WorkSettingPro、HMA、zygisksu 等未改动。内核仍为已验证的 #33；本次没有重建或刷写内核，也没有改动 Linux `.ko` 模块。

## 脚本复现

在资料包根目录的 PowerShell 窗口，设备已处于本资料包的 Iris #33 内核且 `/mnt/stateful_partition/pc-lsposed-migration-20261006/` 中已有原始回滚归档时，可按以下顺序执行。迁移脚本只暂存模块，不自行重启：

```powershell
$TargetHost = '192.168.3.14'
$RemotePackage = '/home/chronos/user/ReSukiSU-SUSFS-PC-r1-20261005'
python .\scripts\pc-ssh.py --host $TargetHost run --sudo .\scripts\migrate-lsposed-iris.sh "$RemotePackage/bin/LSPosed-v2.0.1-7639-release.zip"
python .\scripts\pc-ssh.py --host $TargetHost run --sudo .\scripts\verify-lsposed-pending-iris.sh
python .\scripts\pc-ssh.py --host $TargetHost run --sudo .\scripts\reboot-iris-for-lsposed.sh
```

系统重新启动后，先等待桌面和网络恢复，再继续：

```powershell
python .\scripts\pc-ssh.py --host $TargetHost run --sudo .\scripts\verify-lsposed-after-reboot-iris.sh
python .\scripts\pc-ssh.py --host $TargetHost run --sudo .\scripts\install-lsposed-manager-iris.sh
python .\scripts\pc-ssh.py --host $TargetHost run --sudo .\scripts\verify-lsposed-iris.sh
```

新安装用户可按 [用户手册第 5 节](../../USER-MANUAL.md) 安装 Zygisk Next 与 LSPosed；`scripts/install-lsposed-manager.sh` 会等待 ARC 和注入就绪，注册当前 LSPosed 模块内对应版本的 Manager，然后调用模块入口。每个脚本都会把运行记录写入目标机 `/mnt/stateful_partition`。

## 版本与校验

- LSPosed 模块 ZIP：`bin/LSPosed-v2.0.1-7639-release.zip`，SHA-256：`63185a9d8fbb887f17628a7d9bd7078b840c887d8a2e832c94fd06611efcb3e1`
- 模块内 Manager APK：SHA-256：`55074c31d27d3147986d2458a994daaf9ea1035525eebbcd52f8db3748c0ae89`
- 成功状态：LSPosed v2.0.1 (7639)，Manager version code 7639，安装 APK 与模块 APK 相同，`inject_state:1`、`modules_with_issue:0`，`lspd` 存活。
- 用户交互结果：用户确认 Manager 已成功打开。

目标机上的原始回滚归档和运行日志属于设备私有数据，不放入可分享资料包。公开资料包只包含上述脚本和版本校验信息。

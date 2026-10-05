# Iris Manager 加冕修复记录

日期：2026-10-06  
设备：FydeOS PC Iris，`192.168.3.14`  
范围：仅恢复 ReSukiSU 用户态 daemon 并核验 Manager 加冕状态。

## 现象与原因

Manager 包 `com.resukisu.resukisu` 已安装，UID 为 `10054`，但 ReSukiSU `GET_INFO` flags 为 `0x0`，管理 ioctl 被拒绝。检查发现 `/data/adb/ksud` 是 0 字节文件；`/data/adb/ksu/bin/ksud` 指向该文件，因此守护程序不能正常响应。

## 修复

使用本包的 [`scripts/repair-ksud-coronation-iris.sh`](../../scripts/repair-ksud-coronation-iris.sh)。脚本先核验暂存源的大小和 SHA-256，只在目标仍为已确认的 0 字节空文件时继续；它保留原文件及元数据，再原子替换 `/data/adb/ksud`，恢复 `root:root`、可执行权限和 SELinux 标签。

- 修复源：`/data/local/tmp/ksud-pc-new`
- 修复前目标：0 字节，SHA-256 `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855`
- 安装后：5,780,680 字节，SHA-256 `0911300cc0b7579538e3f3af16cc8323c1a6b8f99aea89c6dcfd0d18e84a7360`
- 报告的版本：`ksud 4.2.0-rc3-32-g8770c7e3 (uapi: 5)`
- 原文件备份：`/data/adb/ksud.pre-crown-repair-20261006T063232Z`

随后重启 ReSukiSU Manager 进程，等待内核重新扫描已安装包并加冕 Manager。内核日志明确记录 `Crowning manager: com.resukisu.resukisu uid=10054, signature_index=0`。

## 修复后核验

```text
GET_INFO version=35203 flags=0x2 features=5 uapi=5
GET_MANAGER_APPID=10054
profile uid=10052 returned_uid=10052 version=4 key='bin.mt.plus' allow_su=True
```

`flags=0x2` 表示 Manager 加冕标志已设置；Manager appid 与应用 UID 一致；MT Manager 的既有授权记录仍为允许 su。此次没有重启设备、重装 APK、修改内核或修改常规部署脚本。

## 复现与留档

运行前需先将本包对应的 ReSukiSU `ksud` 暂存到 `/data/local/tmp/ksud-pc-new`；脚本会严格校验文件并在任何条件不符时拒绝替换。脚本现同时存放在本地资料包和 Iris 上的资料包 `scripts/` 目录，SHA-256 相同：

```sh
sudo bash /home/chronos/user/ReSukiSU-SUSFS-PC-r1-20261005/scripts/repair-ksud-coronation-iris.sh
```

`945b4c6b8760a0af835a1df6a6039d67a58f0b3e9a249e6435c3805746463217`

Iris 资料包中的脚本语法检查通过。不要在其他 ReSukiSU 版本或目标文件不是该空文件时直接复用；脚本内的固定校验值针对本次确认的 ReSukiSU 35203 / UAPI 5 构建。

## 相关状态补充

本次诊断输出还出现过 Zygisk Next `Failed to inject init`，未在此操作中调查；Manager 加冕成功不代表 Zygisk Next 已验证正常。

MT 终端模拟器的 `su` 调用问题后来由用户确认已通过使用 `su` 绝对路径解决。该问题与本次 `ksud` 空文件及 Manager 加冕修复无关；未为解决它修改内核或部署脚本。

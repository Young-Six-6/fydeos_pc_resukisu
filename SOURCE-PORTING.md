# 配置差异

## 固定源码与补丁顺序

| 层 | 输入与用途 |
|---|---|
| ChromiumOS 6.12.54 | `b4e10020ba49ded48a0e34144c5eb2fbc813cc2b` |
| PC 移植层 | `chromeos-to-fydeos-iris.patch` / `chromeos-to-fydeos-apu.patch`，来自原 PC 构建的实际源码差异，包含新增文件 |
| ReSukiSU | `8770c7e324a22895703c4916b8a16520e0b81c79`，完整历史 4503 个提交 |
| ARC namespace 修复 | `resukisu-arc-namespace.patch` |
| SUSFS 与内核 hook | `pc-iris-resukisu-susfs.patch` / `pc-apu-resukisu-susfs.patch`，对应 PC 移植层的最终差异 |
| 配置 | 原厂 `official-*.config` 加 `official-to-*.patch`，生成 `final-*.config` |

`prepare-pc.sh` 使用上表的最终补丁。`susfs-resukisu-kernel-seed.patch` 是迁移时的共用输入留档，最终 PC 补丁已包含其有效改动，不能再次应用。

两条源码补丁链已从固定 ChromiumOS HEAD 在临时 index 中回放，最终 tree 与实际准备目录相同：

- Iris：`399aff3957e17c65f7c6871287da5210cbdddb03`
- APU：`0c7333df2d7e4c306376fbaaec8217dab9f8b761`

编译产物和 `.config` 不属于上述 tree。原先的 KernelSU 链接由最终补丁替换为各自的 ReSukiSU，旧 KernelSU 实现未参与新构建。

## OpenFyde 向前移植

原件索引 `patches/openfyde-originals/sources.json` 固定仓库、提交、路径和文件摘要：ASHMEM 来自 `project-openfyde-patches` 的 `66ac3c9011bfc19407e9e6ada6bf955cdc03568c`，alt-syscall、ESDFS、旧 Intel 图形和 iwlwifi 来自 `640d16dafd25d70b0990549ca868063b70dc1eb9`。

PC 移植补丁保留这些内容：

- ASHMEM 的 6.12 shrinker、vm_flags、unmapped_area 接口适配及 staging 注册。
- ESDFS 的新 inode 时间、fd helper 接口，以及 vfs_read/write 导出。
- alt-syscall 的 x86 entry、thread_info、兼容 syscall 表、sysctl 和 ChromiumOS Android 白名单。
- quota2 的网络命名空间与用户命名空间处理、Android 网络权限选项。
- BPF 挂载/token 的当前 user namespace 权限修复。
- PC 的旧 Intel 图形、iwlwifi firmware、AHCI、AMD suspend/PCI 约束、蓝牙、触摸与 HID sensor 修复，以及版本字符串处理。

## ReSukiSU / SUSFS 适配

内核补丁加入 SUSFS v2.3.0，以及 exec、read、stat、VFS 等 ReSukiSU/SUSFS hook。

ReSukiSU 共用补丁使 UID/EUID 比较使用当前 user namespace；root profile 的 UID/GID/groups 映射回内核 ID。配套 daemon 位于 **Android 容器 `/data/adb/ksud`**，不是 FydeOS 宿主 `/bin/ksud`。安装脚本进入 Android 的 mount/pid/user namespace 设置属主和权限。

内核保留了对 Android init 生命周期的注入，但 Iris 实机未在 Manager 检测之前观察到这些阶段事件。PC 备用 Upstart job 等待 Android 报告启动完成，再留 30 秒宽限期；只对本次启动日志中缺失的阶段调用 ksud。第一次尝试只等 5 秒并出现 Android 启动异常；30 秒版本通过 #33 实机启动验证。诊断细节见 `audit/IRIS-BOOT-HANG-DIAGNOSIS.md`。

## 差异

最终与原厂配置差异：Iris **235 项**，APU **644 项**，完整取值在 `configs/official-to-*.tsv`。

差异包括编译工具能力Iris 原厂有 1192 个模块、参考构建 1190 个；APU 原厂 1579 个、参考构建 1575 个。部分差异是模块改为内建，APU 的 `gpio-crystalcove` 与 `intel_bytcrc_pwrsrc` 配置缺失；Iris 的 PM_GENERIC_DOMAINS、SPI_INTEL 等也有差异。

## ARC 启动等待

 `arc-boot-continue-wait.sh`。避免 Android property service 尚未就绪导致 `/data` 或 APK 安装异常。

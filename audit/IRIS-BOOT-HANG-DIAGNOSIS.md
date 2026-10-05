# Iris 首次启动挂起诊断记录

日期：2026-10-06。范围仅限 FydeOS PC Iris 实体机；没有修改 VMware 项目或 AMD 设备。

## 结论

最可能的故障点是 PC 部署的 ReSukiSU ARC 生命周期备用任务启动过早。第一次启动时，任务在 ARC 尚未稳定时补跑 `ksud post-fs-data`、`services` 和 `boot-completed`；日志随后出现 ARC 挂载权限错误、Zygisk Next `modules_info` 缺失和一次段错误，Android `system_server` 重启，`sys.boot_completed` 没有保持为 1。原内核回滚后，包管理服务和 system_server 恢复稳定。

后续将任务等待时间改为 30 秒，再次启动 #33 后 Android 正常进入桌面，ReSukiSU Manager 注册成功，SUSFS 与内核模块检查通过，system_server 连续 30 秒采样 PID 不变。为了确认等待时间影响，另做了 120 秒等待实验；在备用任务运行前，Manager appid 仍为 `65535`，界面会显示未安装；补偿运行后 appid 变为 `10054`。因此最终保留 30 秒等待，撤销 120 秒设置。

这组对照强烈指向启动时序问题，但无法证明它是首次段错误的唯一原因。记录中的权限错误在后续成功启动中仍可能出现，尚未发现它们阻止桌面启动。

## 证据

### 首次失败与回滚

- 首次 #33 的 `/var/log/ksu-userspace.log`：`09:15:31` 开始等待，`09:16:11` 开始补跑 `post-fs-data` 和 `boot-completed`。
- 当次补偿输出包含 `mount ... /data/resource-cache: Operation not permitted`、`/data/adb/zygisksu/modules_info` 不存在，以及一次 `Segmentation fault`。
- Android `sys.boot_completed=0`，system_server 重启；之后执行 `rollback-pc.sh` 并重启回原 #32。
- 回滚核验：ESP 内核 SHA-256 与原备份一致；原内核模块 1190 个；`service check package` 返回 `found`；旧 `ksud` 为 UAPI 2。旧内核稳定采样期间 `sys.boot_completed=1`，system_server PID 未变。

### 30 秒等待验证

- 第二次 #33：启动日志显示 Manager 包 `com.resukisu.resukisu` UID `10054`，内核 `GET_MANAGER_APPID=10054`。
- `ksud 4.2.0-rc3-32-g8770c7e3 (uapi: 5)`；内核报告 ReSukiSU 35203；SUSFS v2.3.0；1190 个 Iris 模块与清单一致。
- `sys.boot_completed=1`、包服务 `found`；30 秒内六次采样中 system_server PID 保持 `303`。该次 crash buffer 无新记录。
- 实际 Android 模块清单：Zygisk Next `1.5.0 (843)`、LSPosed `v2.0.3 (7716)`。资料包自带的 LSPosed 2.0.1 未覆盖实机已有模块。

### 120 秒等待对照

- 第三次 #33 在备用任务触发生命周期前，Manager APK 已安装、UID 为 `10054`，但 `GET_MANAGER_APPID=65535`；system_server 和包服务正常。这对应界面暂时显示“未安装”。
- 备用任务在启动后约 175 秒补跑阶段，随即 `GET_MANAGER_APPID=10054`，包服务正常，system_server PID `304`；没有新的 crash buffer 记录。
- 这证明“已安装 APK”与“内核已识别 Manager”是两个状态；等待窗口太长会让 ReSukiSU 界面暂时报告未安装。

## 管理器提示说明

`com.resukisu.resukisu` 是本次内核对应的 ReSukiSU Manager，安装包 UID 为 `10054`，内核 appid 已解析为 `10054`。原 `me.weishu.kernelsu` 应用仍保留；它是旧 KernelSU Manager，连接 ReSukiSU 内核时显示版本/内核不匹配是预期现象，不应把它当作 ReSukiSU 管理器。

## 可复现修复

`patches/pc-native-lifecycle-grace.patch` 从 `scripts/install-startup-hook.sh` 的原始版本增加 PC 实际日志标记识别、最多 30 秒 grace window，以及按缺失阶段单独补跑。部署流程继续使用 `scripts/install-arc-wait.sh` 等待 ARC property service；这项 PC 启动时序经验参考了相邻项目 `fydeos-ksu/fixes/arc-boot-continue-wait.sh`，没有复用 VMware 内核或模块。

补丁复现、`bash -n`/Python 语法检查通过；实际部署和重启验证结果如上。当前目标机运行 #33，Manager appid 已为 `10054`。之后安装脚本与目标机配置均恢复为 30 秒；最后一次 120 秒等待实验的运行日志只作诊断，不作为发布配置。

本记录中的 LSPosed v2.0.3 (7716) 是启动挂起排查当时的版本。之后针对该版本的 Manager `Unknown ISA` 闪退，按 VMware 已验证经验迁移到 v2.0.1；修复与结果见 [LSPosed 修复记录](lsposed-iris-20261006/FIX-REPORT.md)。

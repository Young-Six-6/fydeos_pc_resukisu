# 核对记录

本目录用于审阅复现和验证结果，可随资料包发布。运行日志中不包含连接密码或 Android 私有数据备份。`artifacts` 是用户部署需要的内核与配套模块；`audit` 是证明这些产物和操作如何检查的记录。

构建前验证：两个最终源码补丁链回放成功。全新源码准备检查使用本机构建机的 Git 仓库作下载镜像，执行公开 `prepare-pc.sh`，未复用 `.config` 或编译产物。具体结果随后记录。

实体机原内核、模块、启动配置和 Android `/data/adb` 已在 stateful 分区备份；备份内容不放入此目录。

Iris 首次启动故障、回滚、30 秒与 120 秒等待对照见 [IRIS-BOOT-HANG-DIAGNOSIS.md](IRIS-BOOT-HANG-DIAGNOSIS.md)。LSPosed Manager 闪退原因、VMware 经验迁移、修复步骤和最终状态见 [lsposed-iris-20261006/FIX-REPORT.md](lsposed-iris-20261006/FIX-REPORT.md)。

ReSukiSU Manager 因 `ksud` 空文件未加冕的修复、校验结果和复现步骤见 [manager-crown-iris-20261006/FIX-REPORT.md](manager-crown-iris-20261006/FIX-REPORT.md)。

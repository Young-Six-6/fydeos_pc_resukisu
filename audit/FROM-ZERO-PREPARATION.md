# 全新源码准备回放：2026-10-05

公开 `scripts/prepare-pc.sh` 已分别在全新 `kernel-iris` / `kernel-apu` 目录执行。

此次用构建机已有 Git 仓库作网络下载镜像，保留脚本中的官方远端 URL 和固定提交；没有复用原配置文件、生成源码或编译产物。验证包括平台补丁、平台 tree、ReSukiSU 完整历史、共用修复、各自内核集成、原厂配置差异补丁、olddefconfig、最终配置比对和内核 release。

结果：

```text
iris final_tree=399aff3957e17c65f7c6871287da5210cbdddb03 CONFIG_AND_FRESH_PREPARATION_OK
apu final_tree=0c7333df2d7e4c306376fbaaec8217dab9f8b761 CONFIG_AND_FRESH_PREPARATION_OK
```

两份配置与实际并行编译目录的 `.config` 完全一致；最终 tree 与预先独立的补丁回放结果一致。本检查验证了源码准备与配置复现，没有另行重复完整编译，也没有重新验证公网下载连通性。

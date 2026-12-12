# ReSukiSU + SUSFS：FydeOS PC Iris / AMD

注意：此仓库包含agent生成内容，未经人工逐行核对，部署推荐令agent代工

本仓库对应 FydeOS for PC v23.0-SP1 x86_64，内核 `6.12.54-01180-gb4e10020ba49-dirty`，ReSukiSU 35203 / UAPI 5，SUSFS v2.3.0。

| 变体 | 内核与配套模块 | 状态 |
|---|---|---|
| Intel Iris | `artifacts/iris/vmlinuz.A` + `modules-iris.tar.gz`；清单 1190 个模块 | 已在 Iris 实机启动验证：#33、UAPI 5、SUSFS v2.3.0；LSPosed v2.0.1 管理器已成功打开。 |
| AMD / APU | `artifacts/apu/vmlinuz.A` + `modules-apu.tar.gz`；清单 1575 个模块 | 构建与离线检查通过；未测试 AMD 真机 |

新用户先看 [用户手册](USER-MANUAL.md)。自行构建看 [从零构建指南](BUILD-GUIDE.md)，移植与配置差异看 [源码说明](SOURCE-PORTING.md)。

## 目录

- `artifacts/iris`、`artifacts/apu`：分别构建的内核、模块、实际配置、模块清单和构建信息。部署必须使用同一个变体的整套文件。
- `bin`：ReSukiSU x86_64 Manager、UAPI 5 ksud，以及 Zygisk Next 1.5.0 / LSPosed 2.0.1 安装 ZIP。
- `patches`：从固定 ChromiumOS 到完整 PC 移植层，再到 ReSukiSU/SUSFS 的全部源码差异。
- `configs`：原厂、旧 PC 参考、最终配置及差异表。
- `scripts`：构建、检查、SSH 上传、部署、恢复和启动脚本；`install-lsposed-manager.sh` 可为已安装的 PC LSPosed 模块注册配套 Manager，并等待 Zygisk Next 后调用模块入口。


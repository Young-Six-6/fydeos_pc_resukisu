# 从零构建 PC Iris / AMD

目标是 FydeOS PC v23.0-SP1，内核 `6.12.54-01180-gb4e10020ba49-dirty`，ReSukiSU 35203 / UAPI 5，SUSFS v2.3.0。AMD 使用参数 `apu`。所有命令在 Ubuntu 22.04 x86_64 执行。

## 1. 准备环境

将完整资料包复制到构建机主目录，建议预留 50 GB 磁盘、16 GB 内存；两路各 6 个编译任务需 12 个 CPU 和约 32 GB 内存。

```bash
set -euo pipefail
cd "$HOME/ReSukiSU-SUSFS-PC-r1-20261005"
export PC_PACKAGE_DIR="$PWD"
export PC_BUILD_ROOT="$HOME/pc-resukisu-susfs-rebuild"
test ! -e "$PC_BUILD_ROOT"
sudo apt-get update
sudo apt-get install -y bc bison build-essential curl flex libelf-dev libncurses-dev libssl-dev git kmod rsync perl python3 tar xz-utils
sudo apt-get install -y dwarves=1.25-0ubuntu1~22.04.2 pahole=1.25-0ubuntu1~22.04.2
test "$(pahole --version)" = v1.25
bash scripts/install-clang-r536225.sh
```

pahole 固定版本来自 `jammy-updates/universe`；软件源需要启用该仓库。Clang 脚本固定 Android 预编译仓库提交 `70a12c4fe88940ab2b0e6d763492dffa2f07e15a`，使用 Clang/LLD 19.0.1。已有同路径工具链时校验后复用。

## 2. 克隆 ChromiumOS，移植 OpenFyde

```bash
bash scripts/prepare-pc.sh iris
bash scripts/prepare-pc.sh apu
```

这两条命令会分别完成以下步骤，每一步失败都会停止：

1. 从 `https://chromium.googlesource.com/chromiumos/third_party/kernel` 获取提交 `b4e10020ba49ded48a0e34144c5eb2fbc813cc2b`，创建 `kernel-iris` 和 `kernel-apu`。
2. 应用对应的 `chromeos-to-fydeos-*.patch`。补丁包含从 OpenFyde 6.1/6.6 向 6.12 移植的 ASHMEM、alt-syscall、ESDFS，Android quota2，以及 PC 驱动与 ARC 适配。原始 OpenFyde 文件在 `patches/openfyde-originals`；这些原件用于核对来源，不能再次叠加到已经移植的源码上。
3. 核对移植后的 Git tree 与 `*-platform-tree.txt` 一致，防止漏掉新增源码或 Kconfig/Makefile 注册。
4. 分别完整克隆 `https://github.com/ReSukiSU/ReSukiSU.git`，检出 `8770c7e324a22895703c4916b8a16520e0b81c79`。该提交可达历史 4503 个提交，版本码为 35203；不能使用浅克隆替代。
5. 应用 `resukisu-arc-namespace.patch` 和对应的 `pc-*-resukisu-susfs.patch`，将内核中的 `drivers/kernelsu` 链接到各自的 ReSukiSU 源码。
6. 从对应原厂完整配置开始，应用 `official-to-*.patch`，执行 `olddefconfig`，核对与包内最终配置一致。

## 3. 并行编译内核和模块

在同一个终端继续：

```bash
JOBS=6 bash scripts/build-pc.sh iris > "$PC_BUILD_ROOT/logs/runner-iris.log" 2>&1 &
IRIS_PID=$!
JOBS=6 bash scripts/build-pc.sh apu > "$PC_BUILD_ROOT/logs/runner-apu.log" 2>&1 &
APU_PID=$!
wait "$IRIS_PID"
wait "$APU_PID"
```

内存不足时先单路构建或减小 `JOBS`。完整编译日志在 `logs/build-*.log`，退出码在 `*.build.exit`。编译包括 `bzImage` 和全部模块，再运行 `modules_install`、去除调试符号并打包。脚本检查 GPU 驱动、统一 vermagic、模块路径清单、版本码和 SUSFS 符号。

产物分别位于 `$PC_BUILD_ROOT/dist-iris` 和 `dist-apu`：内核 `vmlinuz.A`、模块包 `modules-*.tar.gz`、实际配置、模块清单、构建信息和校验文件。内核版本字符串相同不代表模块可互换；两个变体必须使用自己的整套产物。

## 4. 核对新产物

以下操作会替换当前资料包的预构建产物。需要保留发布包时，先复制资料包后再执行。

```bash
cp -a "$PC_BUILD_ROOT/dist-iris/." "$PC_PACKAGE_DIR/artifacts/iris/"
cp -a "$PC_BUILD_ROOT/dist-apu/." "$PC_PACKAGE_DIR/artifacts/apu/"
python3 scripts/inspect-pc.py iris
python3 scripts/inspect-pc.py apu
```

检查器以非零退出码报告任何失败，核对 bzImage/EFI、内核 payload、全部模块的架构/vermagic、模块内嵌配置、对应参考清单和 GPU 驱动。预期清单为 Iris 1190、APU 1575 个 `.ko`；异常时查看 `module-set.diff`，不能用另一变体的模块补齐。

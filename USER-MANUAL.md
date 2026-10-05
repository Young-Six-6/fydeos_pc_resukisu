# PC 安装 ReSukiSU + SUSFS

适用于 FydeOS for PC v23.0-SP1 x86_64，内核 `6.12.54-01180-gb4e10020ba49-dirty`。Intel Iris 用 `iris`；AMD 用 `apu`。

本文记录按照ssh安装，你也可以只使用终端

## 1. 准备 FydeOS

在“设置 → FydeOS 设置”启用开发者模式并按提示重启。按 Ctrl+Alt+T 打开 crosh，输入 `shell`，执行：

```sh
sudo -i
/usr/sbin/crossystem_mode-switch.sh disable-rootfs-verification
reboot
```

重启后再次打开 crosh → `shell`：

```sh
sudo -i
mount -o remount,rw /
passwd chronos
/usr/libexec/debugd/helpers/dev_features_ssh
ip -brief address
uname -r
grep CHROMEOS_RELEASE_BOARD /etc/lsb-release
```

记录 IP 和刚设置的密码。板型应包含 `fydeos_iris` 或 `fydeos_apu`，内核版本应符合本手册开头。打开一次 Android 应用，等待 Android 子系统初始化完成。

## 2. ssh上传资料包

需要 Python 3。在 PowerShell 中执行以下命令；按提示输入资料包路径、实体机 IP 和变体。

```powershell
$Package = Read-Host '资料包文件夹完整路径'
Set-Location -LiteralPath $Package
$TargetHost = Read-Host 'FydeOS 实体机 IP'
$Variant = Read-Host 'Intel 输入 iris，AMD 输入 apu'
$RemotePackage = '/home/chronos/user/ReSukiSU-SUSFS-PC-r1-20261005'
python -m pip install paramiko
python .\scripts\pc-ssh.py --host $TargetHost upload . $RemotePackage
```

SSH 工具会询问 chronos 密码。

## 3. 备份并部署

继续在同一个 PowerShell 窗口执行：

```powershell
python .\scripts\pc-ssh.py --host $TargetHost run --sudo .\scripts\backup-pc.sh
python .\scripts\pc-ssh.py --host $TargetHost run --sudo .\scripts\deploy-entry.sh $RemotePackage $Variant
```

第一条将当前内核、启动配置、内核模块和 Android `/data/adb` 保存到 stateful 分区，并显示备份路径。第二条自动安装 ReSukiSU Manager，将对应内核和配套模块一起部署，安装 Android 容器中的 `/data/adb/ksud` 和生命周期备用脚本。

终端出现 `DEPLOYED` 后，在 FydeOS 的 crosh → `shell` 中执行：

```sh
sudo reboot
```

## 4. 检查 ReSukiSU

在原 PowerShell 窗口运行：

```powershell
python .\scripts\pc-ssh.py --host $TargetHost run --sudo .\scripts\verify-pc.sh $RemotePackage $Variant
```

出现 `KERNEL_MANAGER_SUSFS_MODULES_OK` 表示内核、Manager 注册、SUSFS 接口和内核模块核对通过。打开  ReSukiSU，检查主页显示已安装。

## 5. Zygisk Next 和 LSPosed

新安装用户：将 `bin` 中的 `Zygisk-Next-1.5.0-843-5217106-release.zip` 和 `LSPosed-v2.0.1-7639-release.zip` 复制到 FydeOS“文件 → 下载”，在 ReSukiSU“模块”页依次从文件安装 Zygisk Next、重启，再安装 LSPosed、重启。桌面和 Android 启动后，在本机 PowerShell 运行下面的命令；脚本会等待 Zygisk Next 注入完成，安装模块自带且版本匹配的 Manager，并调用 LSPosed 模块入口打开管理器：

```powershell
python .\scripts\pc-ssh.py --host $TargetHost run --sudo .\scripts\install-lsposed-manager.sh
```

若 LSPosed v2.0.3 管理器反复闪退，安装本包的 `LSPosed-v2.0.1-7639-release.zip` 并重启，再运行上面的命令。

## 6. 恢复

若可通过 SSH 登录，在同一 PowerShell 窗口执行：

```powershell
python .\scripts\pc-ssh.py --host $TargetHost run --sudo .\scripts\rollback-pc.sh
```

随后在 FydeOS 执行 `sudo reboot`。恢复脚本使用步骤 3 保存的最新备份，恢复内核、内核模块、ksud、root 授权配置和启动脚本；保留当前 Android 模块，并把原完整 `/data/adb` 解包到 Android 临时恢复目录。
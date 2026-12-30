# yudi 原生 macOS 启动配套

当前使用 OrangeFox 16 的原生桌面入口、5.10.272 FKI 和 `kit-27517be01ebde929`。设备树中的 [versions.json](versions.json) 固定内核、集成仓库、启动镜像和启动器。当前实测范围见[原生桌面记录](integration/tools/gpu-native/launch/README.md)。锁屏和解锁后的组合负载仍待验证。

## 在本机核对

从设备树根目录运行。将 `GKI` 指向已检出配套提交的内核目录。新提交仅在本机可用时，将 `MAC` 指向本地 macOS 主仓。已初始化到正确版本的子模块可跳过初始化命令。

~~~sh
set -eu
git -c protocol.allow=never -c protocol.file.allow=always \
  -c submodule.macos/integration.url="file://$MAC" \
  submodule update --init --checkout -- macos/integration
sh macos/verify.sh "$GKI"
~~~

有本地实物时，可额外传入打包输出根目录和镜像路径。该检查不启动程序包，不连接平板。

~~~sh
sh macos/verify.sh "$GKI" --slot "$SLOT" --boot "$BOOT_IMG" --recovery "$RECOVERY_IMG"
~~~

源码检查核对固定的 Git 提交、内核与 FIT 回执、[八个设备模块](modules.sha256)和[十八项原始恢复环境摘要](ramdisk.sha256)。实物检查核对提供的镜像和运行包，含启动器、原生组件、控制器和清单之外的文件。

## 启动链

1. [集成仓库](integration/docs/KERNEL.md)提供配套清单与构建步骤。设备树使用相同版本的 [菜单入口](integration/tools/gpu-native/launch/menu.sh)、[桌面控制器](integration/tools/gpu-native/launch/yudi-recovery.sh)和[停止脚本](integration/tools/gpu-native/launch/yudi-stop.sh)。不再从设备树拷贝第二套运行脚本。
2. 现有恢复镜像为 `47e83909`。切换时[激活脚本](integration/tools/gpu-native/launch/activate.sh)先检查空闲状态和原始摘要，再在本次恢复会话内临时挂载原生菜单。18 项中只有 `/system/bin/yudi-recovery.sh` 的有效摘要改变。新入口只接受 check 和 run，运行目录固定为 `/data/adb/yudi-native`。原恢复环境的启动校验、存储检查和互斥锁仍需保留。
3. 原生菜单失配时停止，核对配套记录。不要用旧运行包、普通橙狐镜像或临时改写的摘要代替。独立构建只写本机目录，不能据此推断已经刷入或通过新一轮真机验收。

## 复现实装恢复镜像

[三个原始工程](REVISIONS)与[其余 414 个固定工程](fox16.refs)提供 Android 基线。设备树常规补丁之后，加上[恢复界面的 19 文件补丁](patches/0008-standalone-recovery.patch)和[六个原始脚本及中文资源](ramdisk/)。这些文件取自设备仓提交 `8128b3673b7e993a94ce106b0fc2599ecc3f7f77`，用于重建激活前的恢复环境。它们不会将旧桌面运行包加入镜像。设备启动原生桌面时仍以本次临时挂载的原生菜单为准。

准备好集成仓库 [OrangeFox 构建说明](integration/tools/reproduce/fox/README.md) 中的本机工具、SDK、交叉编译依赖和固定文本配方。从设备树根目录运行以下命令。将 `MAC` 指向含本轮重建入口的本地集成仓库，若子模块已经更新到对应版本，也可设为 `$PWD/macos/integration`。构建会校验原始基线、八项模块、界面补丁、18 项 ramdisk 资源、未压缩镜像内容和 AVB 签名。

~~~bash
set -eu
DEVICE="$PWD"
FOX16=/home/test/projects/yudi-orangefox/orangefox_16
MAC=/home/test/projects/yudi-macos-xnu
PRIVATE="$MAC/private/native-26B123"
WORK="$MAC/out/new-fox"
bash "$MAC/tools/reproduce/fox/build.sh" "$FOX16" "$DEVICE" "$PRIVATE" "$WORK"
sha256sum "$WORK/recovery.img"
~~~

完整文件应为 104857600 字节，SHA-256 应为 `47e839093de659b9e2403761fc5ac9b20f38c9493be103ea71863107d83fa98b`。原设备树采用 Android 的公开 AVB 测试密钥。保留原始签名与校验方式，勿将其用作发行版本的私有签名。

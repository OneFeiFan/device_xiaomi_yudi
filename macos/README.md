# yudi 原生 macOS 启动配套

当前开发版使用[开机选择页](#开机选择)。解锁数据后点 macOS 即可启动桌面，运行包收到首帧后自动退出橙狐。构建时使用本轮的[内核源码](https://github.com/OneFeiFan/gki-kernel-5.10-xiaomi-pad6max/commit/f9d3f589a00faf13763d75d8fd792c9ed8094716)和[主仓配对步骤](https://github.com/OneFeiFan/yudi-macos-xnu/blob/201897255637705f1bc29863deb1a5eecfd5b0dd/tools/boot-menu/memory/exclusive/README.md#带系统选择页的橙狐)。

## 核对原版配套

[versions.json](versions.json) 和 `macos/integration` 固定的是原版橙狐、5.10.272 FKI 与 `kit-27517be01ebde929` 的配套。下列命令用于核对该版本，选择页版的标识和验收记录见[开机选择](#开机选择)。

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

## 原版启动链

1. [集成仓库](integration/docs/KERNEL.md)提供配套清单与构建步骤。设备树使用相同版本的 [菜单入口](integration/tools/gpu-native/launch/menu.sh)、[桌面控制器](integration/tools/gpu-native/launch/yudi-recovery.sh)和[停止脚本](integration/tools/gpu-native/launch/yudi-stop.sh)。不再从设备树拷贝第二套运行脚本。
2. 原版恢复镜像为 `47e83909`。切换时[激活脚本](integration/tools/gpu-native/launch/activate.sh)先检查空闲状态和原始摘要，再在本次恢复会话内临时挂载原生菜单。18 项中只有 `/system/bin/yudi-recovery.sh` 的有效摘要改变。新入口只接受 check 和 run，运行目录固定为 `/data/adb/yudi-native`。原恢复环境的启动校验、存储检查和互斥锁仍需保留。
3. 原生菜单失配时停止，核对配套记录。不要用旧运行包、普通橙狐镜像或临时改写的摘要代替。独立构建只写本机目录，不能据此推断已经刷入或通过新一轮真机验收。

## 复现原版恢复镜像

[三个原始工程](REVISIONS)与[其余 414 个固定工程](fox16.refs)提供 Android 基线。设备树常规补丁之后，加上[恢复界面的 19 文件补丁](patches/0008-standalone-recovery.patch)和[六个原始脚本及中文资源](ramdisk/)。这些文件取自设备仓提交 `8128b3673b7e993a94ce106b0fc2599ecc3f7f77`，用于重建激活前的恢复环境。它们不会将旧桌面运行包加入镜像。该镜像用于生成选择页版，也可配合原版内核和桌面包回退到临时菜单。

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

## 开机选择

[repack.py](choice/repack.py) 在已有的恢复镜像上加一个选择页，不重编橙狐，也不改变上文逐字节复刻的输入。只修改 ramdisk 中的三个文本文件，其余文件的内容、顺序和权限不变。

| 文件 | 改动 |
| --- | --- |
| `twres/pages/main.xml` | 数据已解锁且选中了运行包时，主页最后转到选择页 |
| `twres/pages/reboot.xml` | `yudi_native` 页改为“选择系统”，提供 macOS、安卓（重启）和橙狐。重启菜单中的原入口也打开此页 |
| `system/bin/yudi-recovery.sh` | 直接转到选中运行包的控制脚本，不再需要每次启动后运行 `rec/activate.sh enable` |

未解锁、未安装、脚本任务和刷机时与原来相同。选橙狐或按返回键后，本次启动不再询问。

沿用上文的 `WORK` 和 `FOX16`，将 `GKI` 指向本轮内核仓，`OUT` 指向新的输出目录。先按主仓配对步骤准备工具链。

~~~sh
mkdir "$OUT"
python3 -IB macos/choice/repack.py "$WORK/recovery.img" "$OUT/recovery-choice.img" "$FOX16/external/avb"
JOBS=12 bash "$GKI/patches/rec-exclusive/build.sh" "$OUT/kernel" 12608 "$OUT/recovery-choice.img"
~~~

内核按恢复镜像的指纹决定是否预留内存。接着按主仓配对步骤构建宿主模块和运行包，向 `pair.py --selector` 传入同一份 `"$OUT/recovery-choice.img"`。`boot` 与 `recovery` 必须成对刷写，并保留现在的一对用于回退。

逻辑测试为 `python3 macos/choice/test_repack.py`。工具已用含真实界面文件的仿真镜像检查，通过 AVB 验证和集成仓库的 `check-ramdisk.py`。

**2026-12-31 实机。** 从源码复刻的 `47e83909` 生成 `55739d3c`，解包对比只有上表三个文件改变。A 槽配套 `boot_a 6d102e83` 和 `kit-251d6ab3363b6f83`。主仓配对脚本已核验镜像并生成对应的 19 项运行清单。解锁后选择页自动显示，点击 macOS 后收到首帧及橙狐退出回执，ADB 自动重连。macOS 解锁后能看到桌面。选择页版不能与原版临时菜单包混用。安卓重启和返回橙狐按钮仅做离线检查。

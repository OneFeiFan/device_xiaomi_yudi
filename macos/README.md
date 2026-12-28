# yudi 橙狐独立启动配套

2026-12-28 的 16 GB 测试机从橙狐进入 macOS 桌面。系统 Wi-Fi 菜单能扫描，未通过原生关联和切换。详见[实机结果](https://github.com/OneFeiFan/yudi-macos-xnu/blob/c41dace20482c38afbd84af006dd19f6cf226a50/docs/REC-WIFI-CONNECTION.md)。

本目录保存设备端的源码差异和实装摘要。常规橙狐构建不自动启用这些文件。复现完整配置需要独立运行包、对应版本的 boot、设备固件及本机系统盘。不要把单个脚本或部分菜单直接刷入设备。

## 对照版本

| 内容 | 位置 |
| --- | --- |
| 设备树、OrangeFox、vold 基线 | [REVISIONS](REVISIONS) 和其余 [Android 工程固定版本](fox16.refs) |
| macOS 启动、返回、恢复、Wi-Fi 选择、文件传输、显示和触控 | [19 个文件的合并补丁](patches/0008-standalone-recovery.patch) |
| 实装启动脚本与设备中文资源 | [ramdisk](ramdisk/) |
| 触控、ADSP 相关模块 | [原设备树](../recovery/root/)及[八项校验值](modules.sha256) |
| 显示和手写笔、键盘 | [宿主源码](https://github.com/OneFeiFan/yudi-macos-xnu/tree/c41dace20482c38afbd84af006dd19f6cf226a50/tools/boot-native)和[输入重建入口](https://github.com/OneFeiFan/yudi-macos-xnu/blob/c41dace20482c38afbd84af006dd19f6cf226a50/tools/boot-menu/input-resume/rebind.py) |
| 无线扫描、文件助手 | [扫描程序](https://github.com/OneFeiFan/yudi-macos-xnu/tree/c41dace20482c38afbd84af006dd19f6cf226a50/tools/boot-menu/wifi/approve/scan)和[文件助手](https://github.com/OneFeiFan/yudi-macos-xnu/tree/c41dace20482c38afbd84af006dd19f6cf226a50/tools/boot-menu/files) |
| 实机 FKI | [内核源码](https://github.com/OneFeiFan/gki-kernel-5.10-xiaomi-pad6max/tree/2fdb9dd02aa4ade4bdd9fb9103ab61c237888c43)，Boot `691f9d17` |
| 实机 recovery | `47e839093de659b9e2403761fc5ac9b20f38c9493be103ea71863107d83fa98b`，见[配套摘要](versions.json)和[18 项文件摘要](ramdisk.sha256) |

## 获取完整源码

在本设备树分支的根目录运行下列命令。GitHub 的 ZIP 下载不含子模块。子模块固定到生成本次配套的源码版本，后续维护请在集成仓库中进行。

~~~sh
git submodule update --init -- macos/integration
test "$(git -C macos/integration rev-parse HEAD)" = c41dace20482c38afbd84af006dd19f6cf226a50
sha256sum -c macos/modules.sha256
~~~

## 重放差异

以下仅重建源文件。请在独立的 OrangeFox fox_16.0 构建目录使用 [REVISIONS](REVISIONS) 指定的原始版本。先按[普通补丁顺序](../patches/README.md)应用 0002、0004、0005、0007 到 `bootable/recovery`，0006 到 `system/vold`。再从 OrangeFox 根目录执行以下命令。

~~~sh
set -eu
dir="$PWD/device/xiaomi/yudi/macos"
git -C bootable/recovery apply --check "$dir/patches/0008-standalone-recovery.patch"
git -C bootable/recovery apply "$dir/patches/0008-standalone-recovery.patch"
~~~

`0008` 已合并独立模式各阶段修改。使用原有分阶段生成工具时，请从固定基线另行开始，避免重复应用。设备树的中文覆盖文件和六个 shell 脚本存放于 `ramdisk/`。菜单、显示桥、扫描器与文件助手须一起打包。可在解包后的 ramdisk 根目录执行 `sha256sum -c "$dir/ramdisk.sha256"` 核对本次记录。

完整重建按[独立桌面装配](https://github.com/OneFeiFan/yudi-macos-xnu/blob/c41dace20482c38afbd84af006dd19f6cf226a50/docs/REC-JOINT-HOME.md)和[无线版装配](https://github.com/OneFeiFan/yudi-macos-xnu/blob/c41dace20482c38afbd84af006dd19f6cf226a50/docs/REC-WIFI-CONNECTION.md)准备依赖。执行集成仓库的构建工具时请使用其固定的原始设备树 `ea948e19`。这里未发布系统盘、个人数据、私有固件和可刷镜像。源码重放通过，未另做一次完整编译和刷机。

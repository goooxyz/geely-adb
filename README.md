# 吉利车机 ADB 助手 · geely-adb

面向吉利车机（银河 OS / Flyme Auto 等安卓车机）的 Windows ADB 交互工具。一个 PowerShell 脚本 + 一个批处理启动器，用菜单完成车机调试常见操作，不用记命令。

最初为吉利博越L（Flyme Auto，2560×1600 横屏）开发并实测，其他吉利车型与安卓车机理论上通用。

**开箱即用**：仓库已内置 `adb\`（platform-tools），下载解压后直接双击 bat 即可，不用另装任何东西。

## 功能

| 序号 | 功能 | 说明 |
|---|---|---|
| 1 | 等待设备 | 60 秒倒计时，可任意键停止；超时可选继续等 |
| 2 | 安装 APK | 自动列出 `app\` 目录下的安装包，输入序号装单个、`all` 批量装、也可粘贴其他路径 |
| 3 | 查看第三方应用 | `pm list packages -3`，带编号 |
| 4 | 卸载应用 | 列表里选包名卸，先试 `pm uninstall --user 0` 再试 `adb uninstall` |
| 5 | 车机信息 | 厂商/型号/安卓版本/系统版本/CPU 架构/屏幕分辨率，可按键中断 |
| 6 | 截图 | `exec-out screencap` 直出，失败回退落盘到 `/data/local/tmp` 再 pull，校验 PNG 头 |
| 7 | 执行自定义命令 | 任意 `adb shell` 命令，20 秒超时，可按键中止 |
| 8 | 重启 adb 服务 | `kill-server` + `start-server` + `reconnect` |
| 9 | 检测 root | 读 `ro.debuggable`/`ro.secure` 给预判，再实测 `adb root` 与 `su -c id` |

安装 APK 使用 `adb install -r -d -g`，支持覆盖安装、降级、自动授予运行时权限。

脚本启动时会按当前时间自动算出车机工程模式码并打印在横幅上。

## 环境要求

- Windows 10 / 11
- PowerShell 5.1（系统自带）或 PowerShell 7（推荐，中文输出与颜色更正常）
- 无需预先安装 ADB 或配置环境变量，`adb\` 已随仓库提供

## 目录结构

```
geely-adb/
├─ app/                      # 放要安装的 .apk，脚本自动扫描（空目录已保留）
├─ adb/                      # 已内置 platform-tools，脚本只从这里找 adb
│  ├─ adb.exe
│  ├─ AdbWinApi.dll          # 必需，缺了能启动但连不上设备
│  ├─ AdbWinUsbApi.dll       # 必需
│  └─ fastboot.exe           # 可选
├─ geely-adb.ps1             # 主脚本
├─ 吉利车机ADB助手.bat        # 双击启动
├─ README.md
└─ LICENSE
```

也支持把官方 `platform-tools` 原样解压成 `platform-tools\` 目录，或直接把 `adb.exe` 放在脚本同级。

**脚本不会去搜索系统 PATH 或其他目录里的 adb**，只用脚本目录自带的那份。整个文件夹拷到任何位置都能直接跑。

## 快速开始

1. 克隆或下载本仓库（已含 `adb\`，无需另装）
2. 把要装的 APK 丢进 `app\`文件夹
3. 双击 `吉利车机ADB助手.bat`
4. 车机侧开启 ADB 调试（见下），插 公对公 USB 数据线
5. 菜单选 `1` 等待连接，连上后选 `2` 装包

想用自己下载的更新版本 platform-tools，直接覆盖 `adb\` 里同名文件即可。

## 车机侧开启 ADB

吉利博越L（Flyme Auto）不同车机可能方式不同：

1. 打开车机电话 App，输入**工程模式码**进入工程模式。这个码不是固定的，要按当时的日期时间算：

   `#*` +（月份 + 5）+ 日期 + 小时（12 小时制：18 点 = 6 点，0 点 = 0），三段都不补零、直接连写

   - 12月15日 11 点 → `#*171511`（17 + 15 + 11）
   - 9月4日 6 点 → `#*1446`（14 + 4 + 6）
   - 9月4日 18 点 = 6 点 → `#*1446`（14 + 4 + 6，与上一条同一个码）
   - 11月20日 20 点 = 8 点 → `#*16208`（16 + 20 + 8）
   - 11月20日 0 点 → `#*16200`（16 + 20 + 0）

   **脚本启动时会直接显示「工程模式码」**，照着在车机电话 App 里输就行，不用自己算。

2. 工程模式设置里打开「ADB 模式」

**这里还需要补充图片及具体文字说明**

3. 如果车机屏幕弹出「允许 USB 调试」时务必点允许（部分25款博越L默认开启了usb调试，不弹就忽略这一步）

数据线建议用 **A 口对 A 口（公对公）** 线，接车机的数据口而不是充电口。普通手机线接转接头常出现识别不到。

## 常见问题

**设备列表为空**
先确认工程模式里 ADB 模式已打开；换线、换 USB 口；拔插后车机会重新弹授权窗。

**显示 `unauthorized`**
车机屏幕上有授权弹窗没点，点「允许」并勾选始终允许。

**显示 `offline`**
选菜单 8 重启 adb 服务，或直接拔插数据线。

**`INSTALL_FAILED_USER_RESTRICTED`**
车机禁止 USB 安装应用，需要在工程模式里放开「允许安装未知来源应用 / USB 安装」。

**`INSTALL_FAILED_UPDATE_INCOMPATIBLE`**
车机上已有同包名但签名不同的版本，先卸载旧版（菜单 4）再装。

**截图失败 `protocol fault ... failed to read stat response`**
车机 adbd 较老 + `/sdcard` 是 FUSE 挂载，`adb pull` 的 stat 会失败。脚本已默认走 `exec-out` 直出，并回退到 `/data/local/tmp`。

**`adb root` 被拒（`adbd cannot run as root in production builds`）**
固件关了 debug 提权，正常现象，不影响装应用、截图等功能。

## 风险声明

- 通过 ADB 向车机安装第三方应用、修改系统设置**存在导致车机异常甚至无法启动的风险**，也可能影响整车保修，请自行评估并做好备份
- `adb root` 只在系统为 `userdebug` 且厂商未关闭提权时可用，重启后失效
- 本项目为个人工具，非任何车企官方软件，与吉利汽车、魅族科技无隶属或合作关系
- 名称中的「吉利」仅用于说明适用车型环境，相关商标归权利人所有；如权利人认为不妥，可更名
- 车机 OTA 升级可能覆盖或清除第三方应用，属正常现象

## 关于 adb

`adb\` 目录里的文件来自 Google 官方 [platform-tools](https://developer.android.com/tools/releases/platform-tools)，随仓库一起提供是为了让工具开箱即用，当前版本为 `adb 33.0.1-8253317`。

- `adb` 本身属于 AOSP 项目，采用 Apache License 2.0，允许再分发
- Google 对 platform-tools 整包的下载使用有 SDK 条款约束，如权利人要求，仓库可随时移除 `adb\` 改为由使用者自行下载
- 需要更新时，用官方 platform-tools 覆盖 `adb\` 内同名文件即可，脚本不做版本校验

仓库**不包含**任何 APK 安装包（`app\` 下只有占位文件），安装包请自行放入。

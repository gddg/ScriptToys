# ScriptToys

一个轻量脚本执行器，可将长时间运行的脚本与一次性脚本集中到一个紧凑窗口中。Windows 版使用 WPF 和 PowerShell 7，macOS 版使用系统自带的 JavaScript for Automation（JXA）和 AppKit，两端共用 `ScriptRunner/config.json`。

## 界面预览

| 平台 | 亮色主题 | 暗色主题 |
| --- | --- | --- |
| Windows | ![Windows 亮色主题](docs/screenshots/light.png) | ![Windows 暗色主题](docs/screenshots/dark.png) |
| macOS | ![macOS 亮色主题](docs/screenshots/macos-light.png) | ![macOS 暗色主题](docs/screenshots/macos-dark.png) |

## 功能

- 通过 `config.json` 配置定时任务和手动任务
- 启动、停止长时间运行的脚本，并显示实时状态
- 内置多标签输出面板，支持自动滚动、快捷操作和状态提示
- Windows 支持 `.ps1`、`.bat`、`.cmd`、快捷方式及其他可执行文件
- macOS 支持 `.sh`、`.bash`、`.zsh`、`.py`、`.ps1` 和可执行文件
- 两端均支持任务配置和 UI 热重载，校验失败时保留上一次有效的界面与配置

## macOS 运行

在访达中双击 [ScriptRunner/main_gui.command](ScriptRunner/main_gui.command) 即可打开原生窗口。首次运行也无需编译、安装 Xcode 或 Node.js。访达会同时打开一个终端窗口。也可在仓库根目录执行：

```sh
./ScriptRunner/main_gui.command
```

示例使用系统自带的 Shell。第一个定时任务随应用启动，在运行期间每天本地时间 18:00 执行 `Task.sh`。关闭窗口会退出应用并停止运行中的任务。运行 Python 或 PowerShell 脚本需安装对应的 `python3` 或 `pwsh`。

### macOS 界面热重载

运行时编辑 [macOS/ui.js](ScriptRunner/macOS/ui.js)，例如将按钮文字“任务操作”改为“我的任务”。保存后约一秒内生效。界面脚本可修改布局、样式、控件和点击处理，返回 `{ root, tasks, log }`。程序在新控件构建成功后替换原界面，保留任务进程、输出和当前标签。脚本语法、控件构建或配置校验出错时，窗口底部显示错误，修正并保存即可恢复。

`macOS/main.js` 负责窗口、事件和热重载，`macOS/tasks.js` 负责配置解析与进程管理。修改这两个文件后重新双击启动。

## Windows 环境要求

- Windows 10/11
- [PowerShell 7](https://aka.ms/powershell)
- .NET Desktop Runtime（由 PowerShell 自带或系统安装）

## Windows 运行

进入项目目录后，可直接双击启动：

```text
ScriptRunner\main_gui.vbs
```

也可以从 PowerShell 启动以查看诊断错误：

```powershell
pwsh -NoLogo -NoProfile -File .\ScriptRunner\main_ui.ps1
```

程序通常跟随 Windows 应用主题。需要临时固定亮色或暗色主题时，可设置环境变量后启动：

```powershell
$env:SCRIPTRUNNER_THEME = 'Light' # 可选：Light、Dark、System
pwsh -NoProfile -File .\ScriptRunner\main_ui.ps1
```

## 配置任务

任务定义位于 `ScriptRunner\config.json`：

```json
{
  "ui": {
    "useBuiltInOutput": true,
    "outputEncoding": "GBK",
    "macOSOutputEncoding": "UTF-8"
  },
  "longRunning": [
    {
      "title": "定时任务",
      "displayName": "启动定时任务",
      "stopDisplayName": "停止定时任务",
      "scriptPath": "scripts/ScheduledTask.ps1",
      "macOSScriptPath": "scripts/ScheduledTask.sh",
      "autoStart": true
    }
  ],
  "oneTime": [
    {
      "title": "手动任务",
      "displayName": "执行任务",
      "scriptPath": "scripts/Task.ps1",
      "macOSScriptPath": "scripts/Task.sh"
    }
  ]
}
```

- `longRunning`：显示为启动/停止切换按钮，适合持续运行的脚本。
- `oneTime`：显示为单次执行按钮，同名任务会自动归入一个分组。
- `autoStart`：程序启动时自动执行长时间任务。
- `scriptPath`：相对于 `ScriptRunner` 目录的脚本路径，也可包含命令行参数。
- `macOSScriptPath`：可选，仅替换 Mac 上的脚本文件路径，参数仍从 `scriptPath` 读取。两端使用同一脚本时省略此项。共享相对路径使用 `/` 分隔，含空格的 `scriptPath` 文件名请用双引号包住。
- `useBuiltInOutput`：为 `true` 时，在窗口内捕获并显示输出。
- `outputEncoding`：设置子进程输出编码；中文 PowerShell 输出可使用 `GBK`。
- `macOSOutputEncoding`：可选，指定 Mac 上的输出编码。任务级编码优先于 `ui` 全局编码，同一级优先使用 Mac 专用值。

修改并保存配置后，运行中的界面会自动校验并应用更改。修改主窗口主体或窗口启动器需要重新启动程序。

## 目录说明

```text
ScriptRunner\
├── main_gui.vbs          # 无控制台窗口启动器
├── main_ui.ps1           # WPF 主窗口
├── config.json           # 任务与输出配置
├── main_gui.command      # macOS 双击启动入口
├── macOS/                # AppKit 窗口、可热重载界面和进程管理
├── scripts\              # 示例定时任务和手动任务
├── ui\                   # 可热重载的 UI 模块
└── tests\                # UI 热重载测试
docs\screenshots\         # README 运行截图
```

UI 模块约定与扩展方法见 [ScriptRunner/ui/README.md](ScriptRunner/ui/README.md)。

## 测试

macOS（在仓库根目录执行）：

```sh
cd ScriptRunner
osascript -l JavaScript tests/macOS.js
```

Windows：

```powershell
pwsh -NoProfile -STA -File .\ScriptRunner\tests\ui_hot_reload.ps1
```

## 许可证

本项目采用 [MIT License](LICENSE)。

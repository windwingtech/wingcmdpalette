# WingCmdPalette — 快捷命令面板

基于 **AutoHotkey v2** 的 Windows 桌面快捷命令面板工具。一个热键唤起面板，即可集中管理常用应用 / 系统命令 / 文件 / 网页搜索，并附带屏幕取色、鼠标坐标、窗口置顶、缩略窗口、窗口切片等一系列实用桌面增强功能。

---

## 功能特性

### 1. 命令面板（书签 Tab）
- 从 `commands.json` 加载命令书签，按 **标签** 分组筛选。
- 支持 **勾选多条 → 批量运行**，或 **双击单条 → 单独运行**。
- `single` 单实例命令：进程已在运行时自动跳过，不重复启动（运行中的命令文字标红）。
- 书签管理菜单：**修改 / 删除** 选中的书签。
- 每条书签可配置独立 **热键**（写在 `commands.json` 的 `hotkey` 字段），启动时动态注册，改配置后自动重建。

### 2. 搜索 Tab
集成四类搜索源，输入即搜（250ms 防抖）：

| 类型 | 说明 |
| --- | --- |
| 应用 | 注册表 App Paths + 开始菜单 `.lnk` 快捷方式 + UWP 应用（`shell:AppsFolder`） |
| 系统命令 | 内置常用命令清单（控制面板、任务管理器、关机、设置项等） |
| 文件 | 通过 [Everything](https://www.voidtools.com/) 的 `Everything64.dll` IPC 极速搜索（需 ≥2 个字符） |
| 网页 | Google / 百度 / Bing / GitHub / Stack Overflow / 知乎 |

搜索结果可 **双击直接打开**，也可选中后点 **「＋ 添加到书签」** 保存为书签。

### 3. 窗口置顶（Win+Shift+T）
切换当前活动窗口的「始终置顶」状态；置顶时通过 DWM 给窗口画 **红色边框**，取消后恢复原色。

### 4. 屏幕取色
调用十字准星取色器，实时放大预览，取色后自动把颜色值复制到剪贴板。

### 5. 鼠标坐标
跟随鼠标实时显示 `X / Y` 坐标（自动避开屏幕边缘），按 `Esc` 退出并把坐标复制到剪贴板。支持多显示器。

### 6. 窗口切片（Win+Shift+S）
框选任意窗口的一块区域，生成一个 **始终置顶的实时切片窗口**（类似画中画 / 放大镜）：
- 拖动移动、边缘拖拽缩放；
- `Ctrl + 滚轮` 等比例缩放（左上角固定）；
- 按住 `Ctrl` 拖拽边缘时 **锁定宽高比**；
- 右键菜单可切换 **「保活」**：目标窗口被最小化时自动移到屏幕外继续渲染，切片画面不静止；目标重新激活时自动移回原位；
- 每显示器 V2 DPI 感知，高分屏 / 多屏缩放坐标正确。

### 7. 缩略窗口（Win+Shift+A）
把当前窗口最小化成一个带图标的小方块（缩略图）：
- 可自由拖动；悬停显示窗口标题；
- 双击缩略图恢复原窗口；
- 原窗口失去焦点时自动隐藏为缩略图。

---

## 目录结构

```
wingcmdpalette/
├── CommandPalette.ahk      ; 主脚本：入口、主窗口 GUI、书签/搜索两 Tab、全局热键
├── commands.json           ; 书签配置（命令列表），启动时加载
├── CommandPalette.ico      ; 托盘 / 脚本图标
├── Everything64.dll        ; Everything IPC 动态库（文件搜索用）
└── Module/
    ├── Config.ahk          ; commands.json 的读写（自研 JSON 解析 / 序列化）
    ├── Search.ahk          ; 搜索提供者：应用 / 系统命令 / 文件 / 网页
    ├── AddCmdDialog.ahk    ; 「添加 / 修改书签」弹窗
    ├── Color.ahk           ; 第三方 Color 颜色类（Komrad Toast, MIT）
    ├── ColorPicker.ahk     ; 第三方屏幕取色器（Komrad Toast, MIT）
    ├── MiniWin.ahk         ; 缩略窗口功能
    ├── WindowSlice.ahk     ; 窗口切片功能
    └── CombinedMouseHook.ahk ; 通用低级鼠标钩子（WH_MOUSE_LL）管理器
```

### 模块依赖关系

```
CommandPalette.ahk
 └─ #Include Module/*
     ├─ Color.ahk ──────── 颜色基础类
     ├─ ColorPicker.ahk ── #Include Color.ahk（取色器）
     ├─ Config.ahk ─────── JSON 读写
     ├─ Search.ahk ─────── 调用 Everything64.dll
     ├─ AddCmdDialog.ahk ─ 书签编辑弹窗
     ├─ MiniWin.ahk ────── #Include CombinedMouseHook.ahk
     └─ WindowSlice.ahk ── #Include CombinedMouseHook.ahk
```

> `CombinedMouseHook.ahk` 是被 `MiniWin` 和 `WindowSlice` 共用的底层鼠标钩子管理器，采用「订阅者」模式：只有存在订阅者时才安装钩子，最后一个注销后自动卸载，避免无谓的全局钩子开销。

---

## 环境依赖与安装

### 运行环境
- **Windows 10 / 11**
- **AutoHotkey v2.0** 及以上（[官网下载](https://www.autohotkey.com/)），脚本首行已声明 `#Requires AutoHotkey v2.0`
- （可选）[Everything](https://www.voidtools.com/) 并保持后台运行 —— 仅「文件搜索」功能需要

### 安装步骤
1. 安装 AutoHotkey v2。
2. 克隆 / 下载本仓库到任意目录，确保以下文件在同一目录：
   - `CommandPalette.ahk`
   - `commands.json`
   - `CommandPalette.ico`
   - `Everything64.dll`（仓库已附带）
   - `Module/` 整个目录
3. 双击 `CommandPalette.ahk` 运行（或在 HBuilderX / VS Code 中用 AHK v2 解释器启动）。
4. 运行后会在系统托盘出现图标，**双击托盘** 或按 `Win+Shift+W` 唤出面板。

### 开机自启（可选）
把 `CommandPalette.ahk` 的快捷方式放入 Windows「启动」文件夹：
`Win+R` → 输入 `shell:startup` → 粘贴快捷方式。

---

## 配置说明：commands.json

所有书签保存在脚本同目录下的 `commands.json`，结构如下：

```json
{
  "commands": [
    {
      "name": "Chrome 浏览器",
      "cmd": "\"C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe\"",
      "tags": ["工作套件", "浏览器"],
      "single": true
    },
    {
      "name": "记事本",
      "cmd": "notepad.exe",
      "tags": ["系统"],
      "single": true,
      "hotkey": "#n"
    }
  ]
}
```

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `name` | string | 是 | 显示名称 |
| `cmd` | string | 是 | 要执行的命令 / 路径，支持带参数；含空格的路径请用双引号包裹 |
| `tags` | string[] | 否 | 标签列表，用于书签页筛选；留空默认归为「未分类」 |
| `single` | bool | 否 | `true` 时若进程已运行则不重复启动（默认 `false`） |
| `hotkey` | string | 否 | 为该书签绑定全局热键，语法同 AHK 热键（如 `"#n"` = Win+N、`"!c"` = Alt+C）；冲突或非法时启动会弹窗提示 |

> 修改 `commands.json` 后，**重新加载脚本**（托盘右键 → Reload，或退出重进）即可生效；通过面板内「添加 / 修改」操作则会实时写回并自动重建。

---

## 快捷键一览

### 全局热键（脚本运行时全局生效）

| 快捷键 | 功能 |
| --- | --- |
| `Win + Shift + W` | 打开 / 激活命令面板 |
| `Win + Shift + T` | 切换当前窗口置顶（置顶画红框） |
| `Win + Shift + A` | 当前窗口缩略为小图标 / 双击恢复 |
| `Win + Shift + S` | 启动窗口切片（框选区域） |

### 书签配置的独立热键

在 `commands.json` 中为某条命令填写 `hotkey` 字段即可绑定专属热键，启动时自动注册。

### 功能内快捷键

| 场景 | 快捷键 | 功能 |
| --- | --- | --- |
| 命令面板 | `Esc` | 隐藏面板 |
| 屏幕取色 | 左键 | 取色并复制到剪贴板 |
| 鼠标坐标 | `Esc` | 退出并复制坐标到剪贴板 |
| 窗口切片选择中 | `Esc` | 取消框选 |
| 切片窗口 | 拖动 / 边缘 | 移动 / 缩放 |
| 切片窗口 | `Ctrl + 滚轮` | 等比例缩放（左上角固定） |
| 切片窗口 | 按住 `Ctrl` 拖边缘 | 锁定宽高比缩放 |
| 切片窗口 | 右键 | 菜单：切换保活 / 关闭 |
| 缩略图 | 双击 | 恢复原窗口 |

---

## 使用说明

### 唤出面板
按 `Win+Shift+W` 或双击托盘图标。面板始终置顶，按 `Esc` 或点关闭会隐藏（不退出）。

### 书签 Tab
1. 顶部 **标签复选框** 用于筛选：勾选标签后，下方只显示命中标签的命令。
2. **勾选命令复选框** → 点「▶ 运行」批量执行；或 **双击某条命令** 单独执行。
3. 运行中的「单实例」命令文字显示为红色。
4. 选中命令后点 **「书签管理 ▼」** 可修改或删除。
5. 底部三个绿色按钮：**屏幕取色 / 鼠标位置 / 窗口切片**。

### 搜索 Tab
1. 输入关键字，勾选要搜索的来源（应用 / 系统命令 / 文件 / 网页）。
2. 结果列表中 **双击** 直接打开。
3. 选中某条结果后点 **「＋ 添加到书签」**，在弹窗里编辑名称 / 命令 / 标签 / 单实例，确定即写入 `commands.json`。

> 文件搜索需要 Everything 正在运行；若 `Everything64.dll` 缺失，脚本会尝试从 Everything 安装目录自动复制一份到脚本目录。

---

## 常见问题

**Q：文件搜索没有结果？**
A：确认 Everything 已启动并完成索引；关键字至少 2 个字符；若弹窗提示 `Everything64.dll 未找到或加载失败`，请把 Everything 安装目录下的 `Everything64.dll` 放到脚本目录，或安装 Everything 到默认路径后重启脚本。

**Q：热键注册失败弹窗？**
A：`commands.json` 里的 `hotkey` 语法非法或与系统 / 其它脚本冲突。按 AHK 热键语法修正（如 `#n`、`^!c`、`+F1`），重载脚本即可。

**Q：窗口切片画面静止 / 不刷新？**
A：目标窗口被最小化后 `PrintWindow` 抓不到新帧。在切片窗口上 **右键 → 开启「保活」**，目标最小化时会被移出屏幕外继续渲染。若提示「该窗口无法移到屏幕外，保活对它无效」，说明该应用会强制纠正窗口位置，保活不适用。

**Q：高分屏下切片坐标 / 边框错位？**
A：脚本已启用每显示器 V2 DPI 感知。请确保系统显示设置的「缩放」为推荐值，且未在 AHK 解释器属性里禁用 DPI 缩放。

**Q：面板打开后不显示书签？**
A：检查 `commands.json` 是否在脚本同目录、JSON 格式是否合法（注意路径里的反斜杠要转义为 `\\`）。

---

## 第三方库与许可

本项目引用了以下第三方 AHK v2 库（均为 MIT License）：

- **Color.ahk** & **ColorPicker.ahk** — by Komrad Toast
  - Color: <https://www.autohotkey.com/boards/viewtopic.php?f=83&t=132433>
  - ColorPicker: <https://www.autohotkey.com/boards/viewtopic.php?f=83&t=132295>

`Everything64.dll` 归 [voidtools](https://www.voidtools.com/) 所有，按其许可协议随附使用。

其余代码为项目自有实现。

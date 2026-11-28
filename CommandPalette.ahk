; ============================================================
;  CommandPalette.ahk - 快捷命令工具
; ============================================================
#Requires AutoHotkey v2.0
#SingleInstance Force

; ★ 全局设置托盘图标和脚本图标（脚本启动时立即生效）
global TRAY_ICO := A_ScriptDir "\CommandPalette.ico"
if FileExist(TRAY_ICO) {
    TraySetIcon(TRAY_ICO)
    ; 也设置脚本图标（用于 MsgBox、InputBox 等系统对话框）
    A_IconTip := "快捷命令工具"
}

; ★ 追加自定义项到默认托盘菜单（保留 AHK 自带的 Window Spy / Help / Reload / Exit 等）
A_TrayMenu.Add()                                    ; 分隔线
A_TrayMenu.Add("打开命令面板", (*) => ShowCmdGui())   ; 自定义项
A_TrayMenu.Default := "打开命令面板"                   ; 双击托盘 = 打开主窗口

#Include ./Module/Color.ahk
#Include ./Module/ColorPicker.ahk
#Include ./Module/WindowSlice.ahk
#Include ./Module/MiniWin.ahk
#Include ./Module/Config.ahk          ; 书签配置读写
#Include ./Module/Search.ahk          ; 搜索提供者
#Include ./Module/AddCmdDialog.ahk    ; 添加到书签弹窗

; ============================================================
;  配置区
; ============================================================
; 从 commands.json 加载书签列表
global Cmds := LoadConfig()

global MyGui := ""
global RunBtn := ""
global BtnManage := ""
global TagBoxes := Map()
global TagOrder := []
global BoxBorder := "", BoxTitle := ""
global CmdChecks := []
global FuncBtns := []           ; 底部功能按钮
global FuncBtnH := []           ; 底部功能按钮各自的高度
global WIN_W := 900, WIN_H := 520
global CARD_W := 200, CARD_H := 28, CARD_GAP := 6
global MARGIN := 10
global BTN_BAR_H := 40          ; 底部按钮栏高度

; ============================================================
;  Tab 头（用两个按钮模拟）
; ============================================================
global TabBtnBookmark := ""
global TabBtnSearch := ""
global CurTab := 1      ; 1 = 书签，2 = 搜索

;  页面控件集合：用于手动显隐
global BookmarkCtrls := []
global SearchCtrls := []

; ============================================================
;  搜索页控件
; ============================================================
global SearchEd := ""
global ProviderChecks := Map()  ; "app"/"cmd"/"file"/"web" -> CheckBox
global ResultLV := ""
global ResultData := []         ; 当前结果数组（与 LV 行一一对应）

; 记录每个被置顶窗口的原始边框颜色：{ hwnd: 原色 }
global TopMostOriginalColors := Map()

; DWM 常量
global DWMWA_BORDER_COLOR := 34
global DWMWA_COLOR_DEFAULT := 0xFFFFFFFF   ; 恢复默认边框
global TOPMOST_BORDER_COLOR := 0x000000FF  ; 红色（DWM 使用 ABGR / 0xAABBGGRR 格式）

; 搜索tab：底部"+书签"按钮
global BtnAddBookmark := ""
global CurResultRow := 0        ; ListView 当前选中行（1-based，0 表示无）

; 动态注册json中的hot‑key热键，保存实例用于销毁
global gDynamicHotkeys := []
RegisterAllJsonHotkeys() ; <<=====新增这一行，加载json完成注册热键

#+w:: ShowCmdGui()
#+t:: ToggleTopMost()
#+A:: ToggleMiniWin()
#+S:: StartWindowSlice()

; ============================================================
;  主窗口
; ============================================================
ShowCmdGui() {
    global MyGui, Cmds, WIN_W, WIN_H, TRAY_ICO
    global TagBoxes, CmdChecks, FuncBtns, BoxBorder, BoxTitle
    global TabBtnBookmark, TabBtnSearch, CurTab

    if IsObject(MyGui) && WinExist(MyGui.Hwnd) {
        MyGui.Show()
        WinActivate MyGui.Hwnd
        return
    }

    MyGui := Gui("+Resize", "快捷命令工具 - Win+Shift+W 弹出 | Win+Shift+T 置顶 | Win+Shift+A 缩略窗口 | Win+Shift+S 切片窗口")
    MyGui.BackColor := "FFFFFF"
    MyGui.SetFont("s10", "Microsoft YaHei UI")
    MyGui.MinSize := "520x420"

    ; ---------- 顶部：两个按钮充当 Tab 头 ----------
    TabBtnBookmark := MyGui.Add("Button", "x10 y8 w80 h28", "书签")
    TabBtnBookmark.OnEvent("Click", (*) => SwitchTab(1))

    TabBtnSearch := MyGui.Add("Button", "x+4 w80 h28", "搜索")
    TabBtnSearch.OnEvent("Click", (*) => SwitchTab(2))

    ; ---------- Tab 下的分隔线 ----------
    MyGui.Add("Text", "x0 y44 w" WIN_W " h2 BackgroundDDDDDD", "")

    ; ---------- 两页控件（同属 MyGui，靠显隐切换） ----------
    BuildBookmarkPage(MyGui)
    BuildSearchPage(MyGui)

    MyGui.OnEvent("Size", GuiResized)
    MyGui.OnEvent("Close", (*) => MyGui.Hide())
    MyGui.OnEvent("Escape", (*) => MyGui.Hide())

    MyGui.Opt("+AlwaysOnTop")
    MyGui.Opt("+OwnDialogs")            ; MsgBox 对话框可见
    MyGui.Show(Format("w{} h{}", WIN_W, WIN_H))
    DllCall("SetClassLongPtr", "Ptr", MyGui.Hwnd, "Int", -26, "Ptr", 0x8)  ; GCL_STYLE = -26, CS_DBLCLKS = 0x0008

    ; 初始显示书签页
    CurTab := 1
    SwitchTab(1)
}

; ============================================================
;  切换 Tab
; ============================================================
SwitchTab(n) {
    global CurTab, BookmarkCtrls, SearchCtrls, WIN_W, WIN_H

    CurTab := n

    for c in BookmarkCtrls {
        c.Visible := (n = 1)
    }
    for c in SearchCtrls {
        c.Visible := (n = 2)
    }

    LayoutControls(WIN_W, WIN_H)
}

; ============================================================
;  构建书签页（Tab1）
; ============================================================
BuildBookmarkPage(gui) {
    global Cmds, TagBoxes, CmdChecks, FuncBtns, FuncBtnH, BoxBorder, BoxTitle, TagOrder
    global CARD_W, CARD_H
    global BookmarkCtrls
    global RunBtn, BtnManage

    BookmarkCtrls := []
    TagBoxes := Map()
    CmdChecks := []
    FuncBtns := []
    FuncBtnH := []
    TagOrder := []

    ; ---------- 标签复选框 ----------
    for c in Cmds {
        for t in c.tags {
            if TagBoxes.Has(t) {
                continue
            }
            cb := gui.Add("CheckBox", "w90", t)
            cb.OnEvent("Click", TagClicked)
            TagBoxes[t] := cb
            TagOrder.Push(t)
            BookmarkCtrls.Push(cb)
        }
    }

    ; ---------- 大框 ----------
    BoxBorder := gui.Add("Text", "BackgroundWhite Border", "")
    BoxTitle := gui.Add("Text", "BackgroundWhite", "命令（双击运行单个命令 | 点击按钮运行批量命令）")
    BookmarkCtrls.Push(BoxBorder)
    BookmarkCtrls.Push(BoxTitle)

    ; ---------- 命令复选框 ----------
    OnMessage(0x0203, OnCmdDoubleClick)   ; WM_LBUTTONDBLCLK
    for c in Cmds {
        cb := gui.Add("CheckBox", Format("w{} h{} BackgroundWhite", CARD_W, CARD_H), c.name)
        cb.OnEvent("Click", UpdateRunBtn)
        CmdChecks.Push(cb)
        BookmarkCtrls.Push(cb)

        ; ★ 检查进程是否已启动，如果启动则文字红色
        exe := GetExeName(c.cmd)
        if (exe != "" && ProcessExist(exe)) {
            cb.SetFont("cRed")
        }
    }

    ; ---------- 运行按钮（大框内底部） ----------
    RunBtn := gui.Add("Text",
        Format("w150 h28 Center 0x200 Background{} cWhite", "1E90FF"),
        "▶ 运 行")
    RunBtn.OnEvent("Click", RunSelected)
    BookmarkCtrls.Push(RunBtn)
    ; ---------- 书签管理按钮（在"运行"右侧，带下拉箭头） ----------
    BtnManage := gui.Add("Text",
        "w100 h28 Center 0x200 BackgroundF0F0F0 cBlack Border",
        "书签管理 ▼")
    BtnManage.OnEvent("Click", ShowManageMenu)
    BookmarkCtrls.Push(BtnManage)

    ; ---------- 底部功能按钮（靠左） ----------
    ; 注意：多行文字必须去掉 0x200(SS_CENTERIMAGE)，否则会被压成单行并截断；
    ;       换行符要用反引号 `n（AHK 不认 \n）；高度 h40 才容得下两行（s10 字号）
    b1 := gui.Add("Text", "w100 h28 Center 0x200 BackgroundE8F5E9 cBlack", "屏幕取色")
    b1.OnEvent("Click", OnPickColor)
    FuncBtns.Push(b1)
    FuncBtnH.Push(28)
    BookmarkCtrls.Push(b1)

    b2 := gui.Add("Text", "w100 h28 Center 0x200 BackgroundE8F5E9 cBlack", "鼠标位置")
    b2.OnEvent("Click", OnMousePos)
    FuncBtns.Push(b2)
    FuncBtnH.Push(28)
    BookmarkCtrls.Push(b2)

    b3 := gui.Add("Text", "w100 h28 Center 0x200 BackgroundE8F5E9 cBlack", "窗口切片")
    b3.OnEvent("Click", OnWindowSlice)
    FuncBtns.Push(b3)
    FuncBtnH.Push(28)
    BookmarkCtrls.Push(b3)

    ; 初始全部隐藏，由 SwitchTab 决定显隐
    for c in BookmarkCtrls {
        c.Visible := false
    }
}

; ============================================================
;  构建搜索页（Tab2）
; ============================================================
BuildSearchPage(gui) {
    global SearchEd, ProviderChecks, ResultLV, ResultData
    global SearchCtrls, BtnAddBookmark

    SearchCtrls := []
    ResultData := []
    ProviderChecks := Map()

    ; ---------- 搜索框 ----------
    lbl := gui.Add("Text", "x20 y60 w60", "搜索：")
    SearchCtrls.Push(lbl)

    SearchEd := gui.Add("Edit", "x80 y56 w600 h28")
    SearchEd.OnEvent("Change", OnSearchChanged)
    SearchCtrls.Push(SearchEd)

    ; ---------- 提供者勾选 ----------
    y := 100
    x := 80
    providers := [
        ["app",  "应用",     true],
        ["cmd",  "系统命令", true],
        ["file", "文件",     true],
        ["web",  "网页",     false]
    ]
    for p in providers {
        opt := Format("x{} y{} w90", x, y)
        if (p[3])                       ; ★ 第三项为 true 才加 Checked
            opt .= " Checked"
        cb := gui.Add("CheckBox", opt, p[2])
        cb.OnEvent("Click", OnSearchChanged)
        ProviderChecks[p[1]] := cb
        SearchCtrls.Push(cb)
        x += 100
    }

    ; ---------- 结果列表 ----------
    ResultLV := gui.Add("ListView", "x20 y135 w680 h280 -Multi Grid",
        ["类型", "名称", "路径 / 命令"])

    ResultLV.ModifyCol(1, 60)
    ResultLV.ModifyCol(2, 240)
    ResultLV.ModifyCol(3, 360)
    ResultLV.OnEvent("ItemSelect", OnResultSelect)
    ResultLV.OnEvent("DoubleClick", OnResultDoubleClick)
    SearchCtrls.Push(ResultLV)

    ; ---------- 底部"+书签"按钮（放在 ListView 下方居中） ----------
    ; 用原生 Button 控件：有独立 HWND，不会被 ListView 重绘覆盖
    BtnAddBookmark := gui.Add("Text",
        "w130 h28 Center 0x200 BackgroundE8F5E9 cBlack Disabled",
        "＋ 添加到书签")
    BtnAddBookmark.OnEvent("Click", OnAddBookmarkClick)
    SearchCtrls.Push(BtnAddBookmark)

    ; 初始全部隐藏
    for c in SearchCtrls {
        c.Visible := false
    }
}

; ============================================================
;  Win+T：切换当前窗口置顶，置顶时画红框
; ============================================================
ToggleTopMost() {
    global TopMostOriginalColors

    hwnd := WinActive("A")
    if !hwnd
        return

    newState := !WinGetAlwaysOnTop(hwnd)
    WinSetAlwaysOnTop(newState, hwnd)

    if (newState) {
        ; 置顶：记录原色 + 设红框
        if !TopMostOriginalColors.Has(hwnd) {
            TopMostOriginalColors[hwnd] := GetWindowBorderColor(hwnd)
        }
        SetWindowBorderColor(hwnd, 0x000000FF)   ; 红
    } else {
        ; 取消置顶：恢复原色
        if TopMostOriginalColors.Has(hwnd) {
            SetWindowBorderColor(hwnd, TopMostOriginalColors[hwnd])
            TopMostOriginalColors.Delete(hwnd)
        } else {
            ; 没记录过，恢复默认
            SetWindowBorderColor(hwnd, 0xFFFFFFFF)
        }
    }
}

; ============================================================
;  DWM 窗口边框颜色
; ============================================================
SetWindowBorderColor(hwnd, color) {
    global DWMWA_BORDER_COLOR

    ; 参数：0xAABBGGRR
    DllCall("dwmapi\DwmSetWindowAttribute",
        "Ptr", hwnd,
        "Int", DWMWA_BORDER_COLOR,
        "UInt*", color,
        "Int", 4)
}

GetWindowBorderColor(hwnd) {
    global DWMWA_BORDER_COLOR

    color := 0
    hr := DllCall("dwmapi\DwmGetWindowAttribute",
        "Ptr", hwnd,
        "Int", DWMWA_BORDER_COLOR,
        "UInt*", &color,
        "Int", 4)

    if (hr != 0)
        return 0xFFFFFFFF   ; 失败返回默认

    return color
}

; ============================================================
;  屏幕取色
; ============================================================
OnPickColor(*) {
    global MyGui

    MyGui.Hide()
    Sleep(100)

    try {
        picker := ColorPicker(True)          ; True = 自动复制颜色到剪贴板
        picker.ViewMode := "crosshair"
        picker.Start()
    } catch as err {
        MsgBox("取色器启动失败：`n" err.Message, "错误", "Iconx")
    }

    ; 取色结束后恢复窗口
    ; MyGui.Show()
    ; WinActivate MyGui.Hwnd
}

OnResultSelect(ctrl, rowNumber, selected) {
    global BtnAddBookmark, CurResultRow

    ; ★ AHK v2 ListView 事件里 RowNumber 是 0-based，+1 转成 1-based
    r := rowNumber + 1

    ; ItemSelect 事件在行被选中/取消选中时触发
    if (selected) {
        CurResultRow := r
    ; 取消选中时，如果就是当前行，清掉
    } else if (CurResultRow = r) {
        CurResultRow := 0
    }

    ; 启用/禁用按钮
    if IsObject(BtnAddBookmark)
        if (CurResultRow > 0) {
            BtnAddBookmark.Opt("BackgroundE8F5E9 cBlack")   ; 可用：浅绿
        } else {
            BtnAddBookmark.Opt("BackgroundAAAAAA cWhite")   ; 不可用：灰
        }
        BtnAddBookmark.Enabled := (CurResultRow > 0)
}

OnAddBookmarkClick(*) {
    global CurResultRow, ResultData, ResultLV

    ; 优先用记录的当前行；没有的话用 ListView 的焦点行
    row := CurResultRow
    if (row <= 0) {
        row := ResultLV.GetNext(0)
    }
    if (row <= 0 || row > ResultData.Length)
        return

    AddResultToBookmark(ResultData[row])
}

; ============================================================
;  鼠标位置显示（Esc 退出）
; ============================================================
global LastMouseX := 0, LastMouseY := 0

OnMousePos(*) {
    global MyGui, LastMouseX, LastMouseY

    MyGui.Hide()
    Sleep(100)

    ; 初始化一次，避免 Esc 时还没刷新过
    MouseGetPos(&LastMouseX, &LastMouseY)

    ; 显示提示
    ToolTip("移动鼠标查看坐标，按 Esc 退出", 10, 10)

    ; 用定时器实时更新坐标
    SetTimer(ShowMousePos, 30)

    ; 等待 Esc
    KeyWait("Esc", "D")
    SetTimer(ShowMousePos, 0)
    ToolTip()

    ; 复制到剪贴板
    A_Clipboard := LastMouseX ", " LastMouseY

    ; 恢复窗口
    ; MyGui.Show()
    ; WinActivate MyGui.Hwnd
}

ShowMousePos(*) {
    global LastMouseX, LastMouseY

    MouseGetPos(&x, &y)
    LastMouseX := x
    LastMouseY := y

    ; 提示框尺寸（估算，按实际文字调整）
    tipW := 150
    tipH := 50
    offset := 16          ; 鼠标右下方的偏移

    ; 获取鼠标所在显示器的边界
    MonitorGetWorkArea(MonitorGetPrimary(), &mL, &mT, &mR, &mB)
    ; 更准确：用鼠标所在显示器
    monIndex := MonitorGetIndexFromPos(x, y)
    if monIndex
        MonitorGetWorkArea(monIndex, &mL, &mT, &mR, &mB)

    ; 默认显示在鼠标右下方
    tipX := x + offset
    tipY := y + offset

    ; 右边超出 → 放到鼠标左侧
    if (tipX + tipW > mR)
        tipX := x - offset - tipW

    ; 下边超出 → 放到鼠标上方
    if (tipY + tipH > mB)
        tipY := y - offset - tipH

    ; 再夹紧到工作区内
    tipX := Max(mL, Min(tipX, mR - tipW))
    tipY := Max(mT, Min(tipY, mB - tipH))

    ToolTip("X: " x "  Y: " y "`n按 Esc 退出", tipX, tipY)
}

MonitorGetIndexFromPos(x, y) {
    count := MonitorGetCount()
    loop count {
        MonitorGet(A_Index, &l, &t, &r, &b)
        if (x >= l && x < r && y >= t && y < b)
            return A_Index
    }
    return 0
}

OnWindowSlice(*) {
    global MyGui
    MyGui.Hide()
    Sleep(100)
    StartWindowSlice()
    ; 框选结束后主窗口不自动恢复，用户需要时可再按 Win+W 弹出
}

OnToggleTopMost(*) {
    global MyGui
    MyGui.Hide()
    Sleep(100)
    ToggleTopMost()
}

; ============================================================
;  Tab2：搜索逻辑
; ============================================================
OnSearchChanged(*) {
    SetTimer(DoSearch, -250)     ; ★ 负值表示只执行一次
}

DoSearch() {
    global SearchEd, ProviderChecks, ResultLV, ResultData
    global CurResultRow, BtnAddBookmark


    q := SearchEd.Value
    if (Trim(q) = "") {
        ResultLV.Delete()
        ResultData := []
        return
    }

    providers := []
    for k, cb in ProviderChecks {
        if cb.Value
            providers.Push(k)
    }
    if (providers.Length = 0)
        return

    results := RunSearch(q, providers)

    ResultLV.Opt("-Redraw")
    ResultLV.Delete()
    ResultData := []

    typeName := Map("app", "应用", "cmd", "命令", "file", "文件", "web", "网页")
    for r in results {
        ResultLV.Add(, typeName[r.type], r.title, r.subtitle)
        ResultData.Push(r)
    }
    ResultLV.Opt("+Redraw")
    CurResultRow := 0
    if IsObject(BtnAddBookmark) {
        BtnAddBookmark.Opt("BackgroundAAAAAA cWhite")
        BtnAddBookmark.Enabled := false
    }
}

OnResultDoubleClick(*) {
    global ResultLV, ResultData

    row := ResultLV.GetNext()
    if (row = 0)
        return

    ; 可选：双击运行后隐藏窗口，与运行按钮行为一致
    MyGui.Hide()

    r := ResultData[row]

    switch r.type {
        case "web":
            Run(r.subtitle)
        case "file", "app":
            Run(r.addCmd)
        case "cmd":
            Run(r.addCmd)
    }
}

AddResultToBookmark(r) {
    global Cmds, TagBoxes

    if !r.addable {
        MsgBox("该结果不支持添加到书签。", "提示", "Iconi")
        return
    }

    existTags := []
    for t, cb in TagBoxes
        existTags.Push(t)

    prefill := {
        name: r.addName,
        cmd: r.addCmd,
        tags: r.addTags,
        single: true
    }

    result := ShowAddCmdDialog(existTags, prefill)
    if !IsObject(result)
        return
    if (result.name = "" || result.cmd = "")
        return

    Cmds.Push({
        name: result.name,
        cmd: result.cmd,
        tags: result.tags.Length ? result.tags : ["未分类"],
        single: result.single
    })
    SaveConfig(Cmds)

    RebuildBookmarkPage()
    MsgBox("已添加：" result.name, "成功", "Iconi")
}

; ============================================================
;  动态重建书签页（添加新命令后）
; ============================================================
RebuildBookmarkPage() {
    global MyGui, CurTab

    ; 重建前先销毁全部动态热键
    UnregisterAllHotkeys()
    ; 为避免复杂的状态管理，直接关闭并重建整个窗口。
    if IsObject(MyGui) && WinExist(MyGui.Hwnd) {
        MyGui.Destroy()
        MyGui := ""
    }
    ShowCmdGui()
    ; 切回书签页
    SwitchTab(1)
    ; 重新从json加载并注册热键
    global Cmds
    Cmds := LoadConfig()
    RegisterAllJsonHotkeys()
}

; ============================================================
;  自适应布局
; ============================================================
LayoutControls(w, h) {
    global RunBtn, TagBoxes, CmdChecks, BoxBorder, BoxTitle, FuncBtns, FuncBtnH, MyGui
    global CARD_W, CARD_H, CARD_GAP, MARGIN, BTN_BAR_H, TagOrder
    global SearchEd, ProviderChecks, ResultLV
    global CurTab
    global BtnAddBookmark
    global BtnManage

    if (CurTab = 1) {
        ; ---------- 标签复选框 ----------
        x := MARGIN, y := 56, tagsBottom := y + 24
        for t in TagOrder {
            cb := TagBoxes[t]
            if (x + 95 > w - MARGIN) {
                x := MARGIN
                y += 26
            }
            cb.Move(x, y)
            x += 95
            tagsBottom := y + 24
        }

        ; 大框位置（底部为按钮栏留出 BTN_BAR_H）
        groupTop := tagsBottom + 14
        groupLeft := MARGIN
        groupWidth := w - MARGIN * 2
        groupHeight := h - groupTop - MARGIN - BTN_BAR_H
        groupHeight := Max(groupHeight, 80)

        BoxBorder.Move(groupLeft, groupTop, groupWidth, groupHeight)
        BoxTitle.Move(groupLeft + 12, groupTop - 8, 350, 16)

        ; 命令复选框网格
        padX := 12, padTop := 26
        innerX := groupLeft + padX
        innerY := groupTop + padTop
        innerW := groupWidth - padX * 2

        cols := Max(1, (innerW + CARD_GAP) // (CARD_W + CARD_GAP))
        startX := innerX

        for i, cb in CmdChecks {
            r := (i - 1) // cols
            c := Mod(i - 1, cols)
            px := startX + c * (CARD_W + CARD_GAP)
            py := innerY + r * (CARD_H + CARD_GAP)
            cb.Move(px, py, CARD_W, CARD_H)
        }

        ; 运行按钮（大框内底部居中）
        ; 运行按钮 + 书签管理按钮（两个按钮整体居中）
        btnH := 28
        btnW1 := 150, btnW2 := 100, gap := 10
        totalW := btnW1 + gap + btnW2
        btnX := groupLeft + (groupWidth - totalW) // 2
        btnY := groupTop + groupHeight - btnH - 10

        RunBtn.Move(btnX, btnY, btnW1, btnH)
        BtnManage.Move(btnX + btnW1 + gap, btnY, btnW2, btnH)

        ; 底部功能按钮（靠左，按各自高度底对齐）
        bx := MARGIN
        i := 1
        for btn in FuncBtns {
            bh := (i <= FuncBtnH.Length) ? FuncBtnH[i] : 28
            btn.Move(bx, h - MARGIN - bh, 100, bh)
            bx += 108
            i++
        }
    } else {
        ; ---------- 搜索页布局 ----------
        if !IsObject(SearchEd) {
            return
        }

        SearchEd.Move(80, 56, w - 120, 28)

        px := 80
        for k, cb in ProviderChecks {
            cb.Move(px, 100)
            px += 100
        }

        ResultLV.Move(20, 135, w - 40, h - 135 - 40)
        ResultLV.ModifyCol(3, Max(60, w - 40 - 60 - 240 - 20))

        ; 底部"+书签"按钮居中
        if IsObject(BtnAddBookmark) {
            bw := 120, bh := 28
            bx := (w - bw) // 2
            by := h - MARGIN - 28
            BtnAddBookmark.Move(bx, by, bw, bh)
        }
    }

    ; 强制重绘
    DllCall("InvalidateRect", "Ptr", MyGui.Hwnd, "Ptr", 0, "Int", 1)
    DllCall("UpdateWindow", "Ptr", MyGui.Hwnd)
}

GuiResized(GuiObj, MinMax, w, h) {
    global WIN_W, WIN_H
    WIN_W := w
    WIN_H := h
    if (MinMax = -1)
        return
    LayoutControls(w, h)
}

GetCheckedIndexes() {
    global CmdChecks
    idx := []
    for i, cb in CmdChecks {
        if cb.Value
            idx.Push(i)
    }
    return idx
}

TagClicked(*) {
    global Cmds, CmdChecks, TagBoxes

    checkedTags := []
    for t, cb in TagBoxes {
        if cb.Value
            checkedTags.Push(t)
    }

    for cb in CmdChecks
        cb.Value := 0

    for i, c in Cmds {
        hit := false
        for t in c.tags
            for ct in checkedTags
                if (t = ct)
                    hit := true
        if hit
            CmdChecks[i].Value := 1
    }
    UpdateRunBtn()
}

UpdateRunBtn(*) {
    global RunBtn
    if IsObject(RunBtn)
        RunBtn.Enabled := (GetCheckedIndexes().Length > 0)
}

RunSelected(*) {
    global MyGui, Cmds

    idx := GetCheckedIndexes()
    if idx.Length = 0
        return

    MyGui.Hide()
    for i in idx {
        cmd := Cmds[i].cmd
        if (Cmds[i].HasProp("single") && Cmds[i].single) {
            exe := GetExeName(cmd)
            if (exe != "" && ProcessExist(exe))
                continue
        }

        try {
            Run(Cmds[i].cmd)
        } catch as err {
            MsgBox("运行失败：" Cmds[i].name "`n" err.Message, "错误", "Iconx")
        }
    }
}

GetExeName(cmd) {
    s := Trim(cmd)
    if s = ""
        return ""
    ; 带双引号包裹的路径
    if (SubStr(s, 1, 1) = '"') {
        endPos := InStr(s, '"', , 2)
        if endPos {
            s := SubStr(s, 2, endPos - 2)
        }
    } else {
        ; 不带引号：不要按空格切！直接取【第一个参数】直到空白分隔，但是是完整可执行文件路径
        ; 区分：路径包含空格（如 C:\My Tools\a.exe）和后面跟参数
        ; 找到第一个空白，但是前提：前面是合法文件
        ; 策略：找到第一个空格，尝试判断前面是不是文件；如果不是，继续往后找
        sp := InStr(s, " ")
        if sp {
            candidate := SubStr(s, 1, sp - 1)
            if FileExist(candidate) {
                s := candidate
            }
            ; 否则说明整个第一块里面本身带空格（没加引号），这种情况 AHk Run 本身就有坑，尽量json里路径加引号
        }
    }
    ; 最终提取文件名
    SplitPath(s, &name)
    return name
}

ShowManageMenu(*) {
    global CmdChecks, Cmds
    global MyGui
    global BtnManage

    ; 收集已勾选的数量
    checkedCount := 0
    checkedIndex := 0
    for i, cb in CmdChecks {
        if (cb.Value) {
            checkedCount++
            checkedIndex := i
        }
    }

    ; 构建菜单
    m := Menu()

    ; 1. 修改书签（仅选中 1 个可用）
    if (checkedCount = 1) {
        m.Add("修改书签", (*) => EditBookmark(checkedIndex))
    } else {
        m.Add("修改书签", (*) => "")       ; 空动作
        m.Disable("修改书签")               ; 变灰
    }

    ; 2. 删除书签（选中 >= 1 可用）
    if (checkedCount > 0) {
        m.Add("删除书签", (*) => DeleteBookmarks())
    } else {
        m.Add("删除书签", (*) => "")
        m.Disable("删除书签")
    }

    ; 显示菜单（在按钮下方弹出）
    if IsObject(BtnManage) {
        scale := A_ScreenDPI / 96        ; 1.0、1.25、1.5、2.0
        BtnManage.GetPos(&bx, &by, &bw, &bh)              ; 逻辑，相对 Gui

        m.Show(Round(bx * scale), Round((by + bh) * scale))
    } else {
        m.Show()
    }
}

EditBookmark(i) {
    global Cmds, TagBoxes

    if (i <= 0 || i > Cmds.Length)
        return

    c := Cmds[i]

    ; 收集已有标签
    existTags := []
    for t, cb in TagBoxes
        existTags.Push(t)

    ; 预填当前值
    prefill := {
        name: c.name,
        cmd: c.cmd,
        tags: c.tags,
        single: c.HasProp("single") && c.single ? true : false
    }

    ; 弹窗（编辑模式）
    result := ShowAddCmdDialog(existTags, prefill, i)
    if !IsObject(result)
        return
    if (result.name = "" || result.cmd = "")
        return

    ; 更新到 Cmds[i]
    Cmds[i] := {
        name: result.name,
        cmd: result.cmd,
        tags: result.tags.Length ? result.tags : ["未分类"],
        single: result.single
    }
    SaveConfig(Cmds)

    ; 重建页面
    RebuildBookmarkPage()
    MsgBox("已修改：" result.name, "成功", "Iconi")
}

DeleteBookmarks() {
    global CmdChecks, Cmds

    ; 收集选中项的索引
    idx := []
    for i, cb in CmdChecks {
        if (cb.Value)
            idx.Push(i)
    }
    if (idx.Length = 0)
        return

    ; 确认
    names := ""
    for i in idx {
        names .= (names = "" ? "" : "、") . Cmds[i].name
    }
    res := MsgBox("确定要删除以下 " . idx.Length . " 个书签吗？`n`n" . names,
                  "确认删除", "YesNo Icon?")
    if (res != "Yes")
        return

    ; 从后往前删（避免索引偏移）
    Loop idx.Length {
        j := idx[idx.Length - A_Index + 1]
        Cmds.RemoveAt(j)
    }
    SaveConfig(Cmds)

    ; 重建页面
    RebuildBookmarkPage()
    MsgBox("已删除 " . idx.Length . " 个书签", "成功", "Iconi")
}

OnCmdDoubleClick(wParam, lParam, msg, hwnd) {
    global CmdChecks, Cmds

    ; 找到双击的是哪个命令复选框
    for i, cb in CmdChecks {
        if (cb.Hwnd = hwnd) {
            ; 只运行这一个命令
            RunSingleCmd(i)
            return 0
        }
    }
}

RunSingleCmd(i) {
    global MyGui, Cmds

    cmd := Cmds[i].cmd
    if (Cmds[i].HasProp("single") && Cmds[i].single) {
        exe := GetExeName(cmd)
        if (exe != "" && ProcessExist(exe))
            return
    }

    try {
        Run(cmd)
    } catch as err {
        MsgBox("运行失败：" Cmds[i].name "`n" err.Message, "错误", "Iconx")
    }

    ; 可选：双击运行后隐藏窗口，与运行按钮行为一致
    MyGui.Hide()
}

;============================================
; 注册json内所有hot‑key动态热键
;============================================
;============================================
; 注册json内所有hot‑key动态热键
;============================================
RegisterAllJsonHotkeys() {
    global Cmds, gDynamicHotkeys
    UnregisterAllHotkeys() ; 先清掉旧的，防止重复注册

    for index, entry in Cmds {
        if !entry.HasProp("hotkey") || entry.hotkey = ""
            continue
        hkStr := entry.hotkey
        ; 传递entry对象给独立回调函数，不再用大段箭头闭包
        try {
            hkObj := Hotkey(hkStr, HotkeyJsonCallback.Bind(entry))
            gDynamicHotkeys.Push(hkObj)
        } catch as err {
            MsgBox("热键注册失败：" hkStr "`n名称：" entry.name "`n" err.Message, "热键错误", "Icon!")
        }
    }
}

;============================================
; 动态热键回调（独立命名函数，修复箭头函数解析报错）
;============================================
HotkeyJsonCallback(cmdItem, *) {
    if (cmdItem.HasProp("single") && cmdItem.single) {
        exe := GetExeName(cmdItem.cmd)
        if (exe != "" && ProcessExist(exe))
            return
    }
    try {
        Run(cmdItem.cmd)
    } catch as err {
        MsgBox("热键执行失败：`n" cmdItem.name "`n" err.Message, "错误", "Iconx")
    }
}

;============================================
; 注销全部动态注册的json热键，清空列表
;============================================
UnregisterAllHotkeys() {
    global gDynamicHotkeys

    try {
        ; 如果gDynamicHotkeys还没有赋值，读取这里直接抛异常，进入catch
        for hk in gDynamicHotkeys {
            try hk.Delete()
        }
        gDynamicHotkeys := []
    } catch {
        ; 捕获“变量未赋值”异常，直接退出，什么都不做
        return
    }
}

;============================================
; 脚本退出钩子：退出前清理动态热键
;============================================
OnExit(*) {
    UnregisterAllHotkeys()
}

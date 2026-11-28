; ============================================================
;  MiniWin.ahk  —— 窗口缩略图标
; ============================================================
#Requires AutoHotkey v2.0
#SingleInstance Off
#Include CombinedMouseHook.ahk

; Hotkey("#+a", ToggleMiniWin)   ; Win+Shift+A

global g_thumbnails := Map()   ; realHwnd -> data
global g_thumbMap := Map()     ; thumbGuiHwnd -> realHwnd
global g_thumbSize := 40
global g_dragHwnd := 0          ; 正在拖动的缩略图 Gui hwnd
global g_dragOffsetX := 0
global g_dragOffsetY := 0
global g_dragging := false
global g_MiniWin_HookId := 0

OnMessage(0x203, OnLButtonDblClk)     ; WM_LBUTTONDBLCLK

; ============ 入口 ============
ToggleMiniWin(*) {
    global g_thumbnails

    hwnd := WinExist("A")
    if !hwnd
        return

    ; 情况 A：活动窗口是缩略图 Gui -> 恢复原窗口
    if g_thumbMap.Has(hwnd) {
        RestoreWindow(g_thumbMap[hwnd])
        return
    }

    ; 情况 B：活动窗口是某个已被缩略的原窗口（一般不会）
    if g_thumbnails.Has(hwnd) {
        RestoreWindow(hwnd)
        return
    }

    ; 情况 C：活动窗口是内部子控件 → 向上找父窗口
    realFromChild := FindRealByChild(hwnd)
    if realFromChild {
        RestoreWindow(realFromChild)
        return
    }

    ; 情况 C：全新窗口 -> 缩略
    MinimizeToThumb(hwnd)
}

FindRealByChild(hwnd) {
    try {
        parent := DllCall("GetParent", "Ptr", hwnd, "Ptr")
        while parent {
            if g_thumbMap.Has(parent)
                return g_thumbMap[parent]
            parent := DllCall("GetParent", "Ptr", parent, "Ptr")
        }
    }
    return 0
}

; ============ 缩略 ============
MinimizeToThumb(hwnd) {
    global g_thumbnails, g_thumbSize, g_thumbMap, g_MiniWin_HookId

    if g_thumbnails.Has(hwnd)
        return

    try
        WinGetPos(&x, &y, &w, &h, "ahk_id " hwnd)
    catch
        return

    title := WinGetTitle("ahk_id " hwnd)

    tx := x + (w - g_thumbSize) // 2
    ty := y + (h - g_thumbSize) // 2

    WinHide("ahk_id " hwnd)

    color := RandomColor()

    thumb := Gui("+AlwaysOnTop -Caption +ToolWindow +LastFound", "MiniWin_Thumb")
    thumb.BackColor := color

    ; ★ 优先尝试获取窗口图标
    hIcon := GetWindowIcon(hwnd)
    if hIcon {
        ; 用 Picture 控件显示图标，自适应大小并居中
        thumb.Add("Picture",
            "x0 y0 w" g_thumbSize " h" g_thumbSize " Center 0xE Background" color,
            "HICON:*" hIcon)
    } else {
        ; 回退：色块 + 方块字符
        thumb.SetFont("s18 Bold", "Segoe UI")
        thumb.Add("Text",
            "x0 y0 w" g_thumbSize " h" g_thumbSize " Center +0x200 Background" color,
            "▣")
    }

    thumb.Show("x" tx " y" ty " w" g_thumbSize " h" g_thumbSize " NoActivate")

    data := {
        hwnd: hwnd,
        hwndThumb: thumb.Hwnd,
        title: title,
        originalX: x,
        originalY: y,
        originalW: w,
        originalH: h,
        isHidden: true,
        gui: thumb,
        hovering: false,
        timerId: 0,
        hIcon: hIcon            ; ★ 保存以便销毁时释放
    }

    data.timerId := SetTimer(CheckFocus.Bind(hwnd), 100)

    g_thumbnails[hwnd] := data
    g_thumbMap[thumb.Hwnd] := hwnd

    if !g_MiniWin_HookId
        g_MiniWin_HookId := MouseHook_Register("MiniWin", MiniWinMouseProc)
}

; ============ 获取窗口图标 ============
GetWindowIcon(hwnd) {
    ; 依次尝试：窗口小图标 → 窗口大图标 → 窗口类小图标 → 窗口类大图标
    static ICON_SMALL := 0
    static ICON_BIG := 1
    static ICON_SMALL2 := 2

    hIcon := 0

    ; 1) 窗口自身的图标（优先小图标，缩略图尺寸小更清晰）
    hIcon := DllCall("SendMessageW", "Ptr", hwnd, "UInt", 0x007F  ; WM_GETICON
        , "Ptr", ICON_SMALL2, "Ptr", 0, "Ptr")
    if !hIcon
        hIcon := DllCall("SendMessageW", "Ptr", hwnd, "UInt", 0x007F
            , "Ptr", ICON_SMALL, "Ptr", 0, "Ptr")
    if !hIcon
        hIcon := DllCall("SendMessageW", "Ptr", hwnd, "UInt", 0x007F
            , "Ptr", ICON_BIG, "Ptr", 0, "Ptr")

    ; 2) 窗口类的图标
    if !hIcon {
        ; GCLP_HICONSM = -34, GCLP_HICON = -14
        hIcon := DllCall("GetClassLongPtrW", "Ptr", hwnd, "Int", -34, "Ptr")
        if !hIcon
            hIcon := DllCall("GetClassLongPtrW", "Ptr", hwnd, "Int", -14, "Ptr")
    }

    ; 3) 从 exe 文件里取默认图标（很多 UWP/控制台窗口前两步拿不到）
    if !hIcon {
        try {
            exePath := WinGetProcessPath("ahk_id " hwnd)
            if exePath {
                ; 提取 exe 关联的小图标（用 PrivateExtractIcons 更精确，
                ; 这里用 SHGetFileInfo 拿大图标更稳，然后转小）
                hIcon := ExtractIconFromFile(exePath)
            }
        }
    }

    if !hIcon
        return 0

    ; ★ 关键：返回的图标句柄可能是共享的，CopyIcon 一份保证我们能安全 DestroyIcon
    hCopy := DllCall("CopyIcon", "Ptr", hIcon, "Ptr")
    return hCopy ? hCopy : hIcon
}

; ============ 从文件提取图标 ============
ExtractIconFromFile(path) {
    ; SHGetFileInfoW 拿 large icon（比 small 清晰，缩略图 40px 够用）
    static SHGFI_ICON := 0x100
    static SHGFI_LARGEICON := 0x0
    static FILE_ATTRIBUTE_NORMAL := 0x80

    ; 分配 SHFILEINFOW 结构（约 700+ 字节，给足）
    size := A_PtrSize = 8 ? 696 : 352
    buf := Buffer(size, 0)

    r := DllCall("shell32\SHGetFileInfoW"
        , "Str", path
        , "UInt", FILE_ATTRIBUTE_NORMAL
        , "Ptr", buf
        , "UInt", size
        , "UInt", SHGFI_ICON | SHGFI_LARGEICON
        , "Ptr")

    if !r
        return 0

    ; hIcon 在结构偏移 A_PtrSize 处
    hIcon := NumGet(buf, A_PtrSize, "Ptr")
    return hIcon
}

; ============ 恢复 ============
RestoreWindow(hwnd) {
    global g_thumbnails, g_thumbMap, g_MiniWin_HookId
    if !g_thumbnails.Has(hwnd)
        return
    data := g_thumbnails[hwnd]

    ; ★ 用 timerId 取消（不是 Bind 出来的新函数）
    if data.timerId
        SetTimer(data.timerId, 0)

    try {
        WinShow("ahk_id " hwnd)
        WinMove(data.originalX, data.originalY, data.originalW, data.originalH, "ahk_id " hwnd)
        WinActivate("ahk_id " hwnd)
    }

    g_thumbMap.Delete(data.hwndThumb)
    try data.gui.Destroy()

    ; ★ 释放图标句柄
    if data.HasProp("hIcon") && data.hIcon
        DllCall("DestroyIcon", "Ptr", data.hIcon)

    g_thumbnails.Delete(hwnd)

    ToolTip()
    if g_thumbnails.Count = 0 {
        if g_MiniWin_HookId {
            MouseHook_Unregister(g_MiniWin_HookId)
            g_MiniWin_HookId := 0
        }
    }
}

; ============ 双击缩略图：显示窗口 ============
ShowFromThumb(hwnd) {
    if !g_thumbnails.Has(hwnd)
        return
    data := g_thumbnails[hwnd]

    try {
        WinShow("ahk_id " hwnd)
        WinMove(data.originalX, data.originalY, data.originalW, data.originalH, "ahk_id " hwnd)
        WinActivate("ahk_id " hwnd)
    }
    data.isHidden := false
    try data.gui.Hide()
    ToolTip()
}

; ============ 定时检查焦点 ============
CheckFocus(hwnd) {
    if !g_thumbnails.Has(hwnd)
        return
    data := g_thumbnails[hwnd]
    if data.isHidden
        return
    if g_dragging
        return

    if !WinActive("ahk_id " hwnd) {
        try WinHide("ahk_id " hwnd)
        data.isHidden := true
        try data.gui.Show("NoActivate")
    }
}

; nCode, wParam, lParam
MiniWinMouseProc(nCode, wParam, lParam) {
    global g_thumbnails, g_thumbMap, g_dragHwnd
    global g_dragOffsetX, g_dragOffsetY, g_dragging

    if (nCode < 0)
        return DllCall("CallNextHookEx", "Ptr", 0, "Int", nCode, "Ptr", wParam, "Ptr", lParam, "Ptr")

    ; MSLLHOOKSTRUCT: pt.x(0), pt.y(4)
    x := NumGet(lParam, 0, "Int")
    y := NumGet(lParam, 4, "Int")

    ; ---------- 左键按下 ----------
    if (wParam = 0x0201) {
        ; 找到鼠标下是哪个缩略图
        for realHwnd, data in g_thumbnails {
            if data.isHidden {
                th := data.hwndThumb
                WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " th)
                if (x >= wx && x < wx + ww && y >= wy && y < wy + wh) {
                    g_dragging := true
                    g_dragHwnd := realHwnd
                    ; ★ 参考 WindowSlice：记录鼠标相对窗口左上角的偏移
                    g_dragOffsetX := x - wx
                    g_dragOffsetY := y - wy
                    return DllCall("CallNextHookEx", "Ptr", 0, "Int", nCode, "Ptr", wParam, "Ptr", lParam, "Ptr")
                }
            }
        }
    }

    ; ---------- 鼠标移动 ----------
    else if (wParam = 0x0200) {
        if g_dragging && g_dragHwnd {
            data := g_thumbnails.Has(g_dragHwnd) ? g_thumbnails[g_dragHwnd] : 0
            if data {
                ; ★ 用鼠标位置 - 起始偏移 = 新窗口左上角
                nx := x - g_dragOffsetX
                ny := y - g_dragOffsetY
                try data.gui.Move(nx, ny)
            }
        }
        ; 悬停提示
        UpdateHoverTip(x, y)
    }

    ; ---------- 左键释放 ----------
    else if (wParam = 0x0202) {
        if g_dragging {
            g_dragging := false
            g_dragHwnd := 0
        }
    }

    return false    ; 没处理，让其它订阅者也能看到
}

; 悬停提示
UpdateHoverTip(mx, my) {
    global g_thumbnails, g_dragging
    if g_dragging
        return
    for realHwnd, data in g_thumbnails {
        if !data.isHidden
            continue
        th := data.hwndThumb
        WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " th)
        if (mx >= wx && mx < wx + ww && my >= wy && my < wy + wh) {
            if !data.hovering {
                data.hovering := true
                ToolTip(data.title)
            }
            return
        }
    }
    ; 不在任何图标上 → 关提示
    cleared := false
    for realHwnd, data in g_thumbnails {
        if data.hovering {
            data.hovering := false
            cleared := true
        }
    }
    if cleared
        ToolTip()
}

; ============ 鼠标消息处理（关键：用坐标反查属于哪个缩略图）============
GetThumbRealHwndByMsg(hwnd) {
    ; hwnd 可能是 Gui 顶层，也可能是内部的 Text 控件
    ; 先直接查
    if g_thumbMap.Has(hwnd)
        return g_thumbMap[hwnd]
    ; 再向上找父窗口
    try {
        parent := DllCall("GetParent", "Ptr", hwnd, "Ptr")
        while parent {
            if g_thumbMap.Has(parent)
                return g_thumbMap[parent]
            parent := DllCall("GetParent", "Ptr", parent, "Ptr")
        }
    }
    return 0
}

OnLButtonDblClk(wParam, lParam, msg, hwnd) {
    realHwnd := GetThumbRealHwndByMsg(hwnd)
    if !realHwnd
        return
    ShowFromThumb(realHwnd)
}

; ============ 工具 ============
RandomColor() {
    r := Random(60, 200)
    g := Random(60, 200)
    b := Random(60, 200)
    return Format("{:02X}{:02X}{:02X}", r, g, b)
}

; ============================================================
;  CombinedMouseHook.ahk
;  通用低级鼠标钩子（WH_MOUSE_LL）管理器
;
;  用法：
;     id := MouseHook_Register("名字", MyProc)
;     ; MyProc(nCode, wParam, lParam) 返回 true 表示事件已被处理
;     ; 返回 false 表示继续分发给其它订阅者
;     MouseHook_Unregister(id)
;
;  说明：
;     - 钩子只在"至少有一个订阅者"时安装，最后一个注销后自动卸载。
;     - 本文件不引用任何其它 .ahk。
;     - 订阅回调必须保存到全局变量，防止被 GC 回收。
; ============================================================
#Requires AutoHotkey v2.0

global g_MouseHook_Handle := 0
global g_MouseHook_Callback := 0
global g_MouseHook_Subs := Map()   ; id -> { name, proc }
global g_MouseHook_NextId := 0

; ------------------------------------------------------------
;  注册一个订阅者
;  name : 调试用名称（可空）
;  proc : 函数对象或函数名字符串
;  返回  : 订阅 id（用于注销）
; ------------------------------------------------------------
MouseHook_Register(name, proc) {
    global g_MouseHook_Subs, g_MouseHook_NextId

    if Type(proc) = "String"
        proc := Func(proc)

    g_MouseHook_NextId += 1
    id := g_MouseHook_NextId
    g_MouseHook_Subs[id] := { name: name, proc: proc }

    MouseHook_EnsureInstalled()
    return id
}

; ------------------------------------------------------------
;  注销
; ------------------------------------------------------------
MouseHook_Unregister(id) {
    global g_MouseHook_Subs
    if g_MouseHook_Subs.Has(id)
        g_MouseHook_Subs.Delete(id)

    if g_MouseHook_Subs.Count = 0
        MouseHook_Uninstall()
}

; ------------------------------------------------------------
;  主动清空所有订阅（一般不用调）
; ------------------------------------------------------------
MouseHook_UnregisterAll() {
    global g_MouseHook_Subs
    g_MouseHook_Subs := Map()
    MouseHook_Uninstall()
}

MouseHook_IsInstalled() {
    global g_MouseHook_Handle
    return g_MouseHook_Handle != 0
}

; ------------------------------------------------------------
;  内部：安装/卸载
; ------------------------------------------------------------
MouseHook_EnsureInstalled() {
    global g_MouseHook_Handle, g_MouseHook_Callback

    if g_MouseHook_Handle
        return
    if g_MouseHook_Subs.Count = 0
        return

    ; 保存回调对象，防止被 GC
    g_MouseHook_Callback := CallbackCreate(MouseHook_Dispatch, "Fast", 3)

    ; WH_MOUSE_LL = 14
    g_MouseHook_Handle := DllCall("SetWindowsHookEx",
        "Int", 14, "Ptr", g_MouseHook_Callback, "Ptr", 0, "UInt", 0, "Ptr")

    if !g_MouseHook_Handle {
        OutputDebug "CombinedMouseHook: 安装失败 err=" A_LastError
        CallbackFree(g_MouseHook_Callback)
        g_MouseHook_Callback := 0
    }
}

MouseHook_Uninstall() {
    global g_MouseHook_Handle, g_MouseHook_Callback
    if g_MouseHook_Handle {
        DllCall("UnhookWindowsHookEx", "Ptr", g_MouseHook_Handle)
        g_MouseHook_Handle := 0
    }
    if g_MouseHook_Callback {
        CallbackFree(g_MouseHook_Callback)
        g_MouseHook_Callback := 0
    }
}

; ------------------------------------------------------------
;  分发到所有订阅者
; ------------------------------------------------------------
MouseHook_Dispatch(nCode, wParam, lParam) {
    global g_MouseHook_Subs

    if (nCode < 0)
        return DllCall("CallNextHookEx", "Ptr", 0, "Int", nCode, "Ptr", wParam, "Ptr", lParam, "Ptr")

    ; 遍历订阅者，谁返回 true 谁就"吃掉"事件（不传下去）
    ; 复制一份 key 列表，避免回调里注销导致迭代异常
    for id, sub in g_MouseHook_Subs {
        try {
            handled := sub.proc.Call(nCode, wParam, lParam)
            if handled
                return 1
        } catch as e {
            OutputDebug "CombinedMouseHook: 订阅者 [" sub.name "] 出错: " e.Message
        }
    }

    return DllCall("CallNextHookEx", "Ptr", 0, "Int", nCode, "Ptr", wParam, "Ptr", lParam, "Ptr")
}

; ============================================================
;  ★ 通用鼠标/窗口/DPI 辅助（供订阅者使用）
; ============================================================

; ---- 鼠标位置（物理像素） ----
MouseHook_GetCursorPos(&x, &y) {
    pt := Buffer(8, 0)
    DllCall("GetCursorPos", "Ptr", pt)
    x := NumGet(pt, 0, "Int")
    y := NumGet(pt, 4, "Int")
}

; ---- 取屏幕点处的窗口 ----
MouseHook_WindowFromPoint(x, y) {
    pt := Buffer(8, 0)
    NumPut("Int", x, pt, 0)
    NumPut("Int", y, pt, 4)
    return DllCall("WindowFromPoint", "Ptr", pt, "Ptr")
}

; ---- 从某窗口沿父链/祖先向上找，返回第一个满足 pred(hwnd) 的窗口 ----
;  pred 为函数对象，返回 true 表示命中
MouseHook_FindAncestor(hwnd, pred) {
    h := hwnd
    while (h) {
        try {
            if pred.Call(h)
                return h
        }
        h := DllCall("GetParent", "Ptr", h, "Ptr")
    }
    if hwnd {
        root := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr")  ; GA_ROOT
        if root && root != hwnd {
            try {
                if pred.Call(root)
                    return root
            }
        }
    }
    return 0
}

; ---- 低级鼠标钩子：从 MSLLHOOKSTRUCT 提取滚轮 delta（有符号） ----
;  lParam 是指向 MSLLHOOKSTRUCT 的指针，不是 WM_MOUSEWHEEL 的 lParam
;  结构布局（x64）：
;    +0   POINT pt (8 bytes)
;    +8   DWORD mouseData  ← 滚轮 delta 在这里
;    +12  DWORD flags
;    +16  DWORD time
;    +24  ULONG_PTR dwExtraInfo
MouseHook_WheelDelta(lParam) {
    if !lParam
        return 0
    md := NumGet(lParam, 8, "UInt")   ; mouseData
    d := (md >> 16) & 0xFFFF
    if (d > 32767)
        d -= 65536
    return d
}
MouseHook_WheelSteps(lParam) {
    return MouseHook_WheelDelta(lParam) / 120.0
}

; ---- 修饰键状态 ----
MouseHook_IsCtrlDown()  => GetKeyState("Ctrl",  "P")
MouseHook_IsShiftDown() => GetKeyState("Shift", "P")
MouseHook_IsAltDown()   => GetKeyState("Alt",   "P")
MouseHook_IsEscapeDown() => GetKeyState("Escape",   "P")
MouseHook_IsLButtonDown() => GetKeyState("LButton",   "P")
MouseHook_IsRButtonDown() => GetKeyState("RButton",   "P")

; ---- 只关心滚轮事件的辅助：包一层，只有滚轮才回调 ----
;  proc(nCode, wParam, lParam) 只在 WM_MOUSEWHEEL/WM_MOUSEHWHEEL 时调用
;  返回 true 表示吞掉
MouseHook_OnWheel(name, proc, opts := "") {
    ; opts 可选："ctrl" / "shift" / "alt"，组合用 "+" 连接，如 "ctrl+shift"
    requireCtrl  := InStr(opts, "ctrl")  ? true : false
    requireShift := InStr(opts, "shift") ? true : false
    requireAlt   := InStr(opts, "alt")   ? true : false

    wrapper := (nCode, wParam, lParam) => (
        (wParam = 0x020A || wParam = 0x020E)           ; MOUSEWHEEL / MOUSEHWHEEL
        && (!requireCtrl  || MouseHook_IsCtrlDown())
        && (!requireShift || MouseHook_IsShiftDown())
        && (!requireAlt   || MouseHook_IsAltDown())
        && proc.Call(nCode, wParam, lParam)
    )
    ; 注意：lambda 返回 false 时视为"未处理"，继续分发
    return MouseHook_Register(name, wrapper)
}

; ---- DPI ----
MouseHook_GetDpiScale(hwnd) {
    dpi := DllCall("GetDpiForWindow", "Ptr", hwnd, "UInt")
    return dpi ? dpi / 96 : 1.0
}
MouseHook_GetDpiScaleAtCursor() {
    pt := Buffer(8, 0)
    DllCall("GetCursorPos", "Ptr", pt)
    hMon := DllCall("MonitorFromPoint", "Ptr", pt, "UInt", 2, "Ptr")   ; NEAREST
    dpiX := 0, dpiY := 0
    DllCall("Shcore\GetDpiForMonitor", "Ptr", hMon, "Int", 0,
        "UInt*", &dpiX, "UInt*", &dpiY)
    return dpiX ? dpiX / 96 : 1.0
}

; ---- 虚拟屏幕边界（物理像素） ----
MouseHook_VirtualScreenBounds(&x, &y, &w, &h) {
    x := DllCall("GetSystemMetrics", "Int", 76, "Int")
    y := DllCall("GetSystemMetrics", "Int", 77, "Int")
    w := DllCall("GetSystemMetrics", "Int", 78, "Int")
    h := DllCall("GetSystemMetrics", "Int", 79, "Int")
}
; ============================================================
;  ★ 通用窗口缩放组件
; ============================================================

; ------------------------------------------------------------
;  MouseHook_ResizeWindowAroundCenter
;  以窗口中心为锚点，按比例缩放窗口
;
;  参数：
;    hwnd      目标窗口
;    factor    缩放倍数（>1 放大，<1 缩小），如 1.1 / 0.9
;    opts      可选配置，对象或空：
;      {
;        MinW: 80,          ; 最小宽度（物理像素），默认 20
;        MinH: 80,          ; 最小高度，默认 20
;        AspectRatio: 0,    ; >0 时强制保持该宽高比；0 表示不约束
;        MaxW: 0, MaxH: 0,  ; >0 时限制最大尺寸
;        Anchor: "center"   ; "center" / "topleft"
;      }
;
;  返回 true 表示成功执行
; ------------------------------------------------------------
MouseHook_ResizeWindowAroundCenter(hwnd, factor, opts := 0) {
    if !hwnd || factor <= 0
        return false

    ; 解析 opts
    minW := 20, minH := 20, ratio := 0, maxW := 0, maxH := 0
    anchor := "center"
    if IsObject(opts) {
        if opts.HasProp("MinW")        && opts.MinW > 0
            minW := opts.MinW
        if opts.HasProp("MinH")        && opts.MinH > 0
            minH := opts.MinH
        if opts.HasProp("AspectRatio") && opts.AspectRatio > 0
            ratio := opts.AspectRatio
        if opts.HasProp("MaxW")        && opts.MaxW > 0
            maxW := opts.MaxW
        if opts.HasProp("MaxH")        && opts.MaxH > 0
            maxH := opts.MaxH
        if opts.HasProp("Anchor")      && opts.Anchor != ""
            anchor := opts.Anchor
    }

    WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " hwnd)
    if (ww < 1 || wh < 1)
        return false

    ; 无 AspectRatio 时，如果调用方希望保持当前比例，就取当前比例
    if (ratio <= 0)
        ratio := ww / wh

    ; 先按 factor 缩放
    newW := Round(ww * factor)
    newH := Round(wh * factor)

    ; 保持宽高比（以宽度为准，再校正高度）
    newH := Round(newW / ratio)

    ; 最小尺寸
    if (newW < minW) {
        newW := minW
        newH := Round(newW / ratio)
    }
    if (newH < minH) {
        newH := minH
        newW := Round(newH * ratio)
    }

    ; 最大尺寸
    if (maxW > 0 && newW > maxW) {
        newW := maxW
        newH := Round(newW / ratio)
    }
    if (maxH > 0 && newH > maxH) {
        newH := maxH
        newW := Round(newH * ratio)
    }

    ; 计算新左上角
    if (anchor = "topleft") {
        newX := wx
        newY := wy
    } else {
        cx := wx + ww / 2.0
        cy := wy + wh / 2.0
        newX := Round(cx - newW / 2.0)
        newY := Round(cy - newH / 2.0)
    }

    DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0,
        "Int", newX, "Int", newY, "Int", newW, "Int", newH,
        "UInt", 0x0004 | 0x0010)   ; SWP_NOZORDER | SWP_NOACTIVATE
    return true
}

; ------------------------------------------------------------
;  MouseHook_ResizeWindowByWheelSteps
;  便捷封装：按"滚轮步数"缩放窗口（每步 10%）
;  steps > 0 放大，steps < 0 缩小；可一次多步
;  返回同 MouseHook_ResizeWindowAroundCenter
; ------------------------------------------------------------
MouseHook_ResizeWindowByWheelSteps(hwnd, steps, opts := 0) {
    if !steps
        return false
    factor := 1.0 + 0.10 * steps
    if (factor < 0.05)
        factor := 0.05
    return MouseHook_ResizeWindowAroundCenter(hwnd, factor, opts)
}

OnExit((*) => MouseHook_Uninstall())
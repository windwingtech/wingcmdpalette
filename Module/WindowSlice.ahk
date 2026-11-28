; ============================================================
;  WindowSlice.ahk
; ============================================================
#Requires AutoHotkey v2.0
#Include CombinedMouseHook.ahk

; ★ 强制脚本 DPI 感知（每显示器 V2），统一鼠标/GUI 坐标为物理像素
;   必须在任何 GUI 创建之前执行
DllCall("SetProcessDpiAwarenessContext", "Ptr", -4, "Ptr")

; ============================================================
;  配置区
; ============================================================
global g_CFG := {
    ; --- 遮罩 ---
    MaskColor: "000000",   ; 遮罩背景色（黑）
    MaskTransparency: 80,         ; 遮罩透明度 0~255，越小越透明
    ; --- 选择框 ---
    SelRectColor: "FF0000",   ; 选择框填充色（红）
    SelRectTransparency: 160,     ; 选择框透明度 0~255
    ; --- 切片窗口边框 ---
    SliceBorderColor: "FF0000",   ; 边框颜色（红）
    SliceBorderWidth: 2,          ; 边框粗细（像素，物理像素）
    ; --- 缩放 ---
    ResizeGrip: 8                 ; 边缘缩放热区大小（物理像素）
}

global g_SliceInstances := Map()
global g_SliceSubclassCb := 0
global g_SliceCursorCb := 0
; ★ 保活（假最小化）：目标被最小化时把它移出屏幕外继续渲染，切片才不会静止
;   默认关闭，右键切片窗口可单独开启
global g_SliceKeepAliveHook := 0
global g_SliceKeepAliveCb := 0

global g_SliceSelecting := false
global g_SliceSelGui := ""
global g_SliceSelStartX := 0, g_SliceSelStartY := 0
global g_SliceSelCurX := 0, g_SliceSelCurY := 0
global g_SliceSelTargetHwnd := 0
global g_SliceSelRect := ""
global g_SliceDragging := false

; HT* 常量（WM_NCHITTEST 返回值）
global HTLEFT := 10, HTRIGHT := 11, HTTOP := 12, HTTOPLEFT := 13
global HTTOPRIGHT := 14, HTBOTTOM := 15, HTBOTTOMLEFT := 16
global HTBOTTOMRIGHT := 17, HTCAPTION := 2

; ============================================================
;  入口：启动截图选择模式
; ============================================================
StartWindowSlice() {
    global g_SliceSelecting, g_SliceSelGui, g_SliceSelRect, g_SliceCursorCb
    global g_SliceSelStartX, g_SliceSelStartY, g_SliceSelCurX, g_SliceSelCurY
    global g_SliceSelTargetHwnd, g_SliceDragging

    if g_SliceSelecting
        return

    g_SliceSelecting := true
    g_SliceDragging := false
    g_SliceSelStartX := 0, g_SliceSelStartY := 0
    g_SliceSelCurX := 0, g_SliceSelCurY := 0
    g_SliceSelTargetHwnd := 0

    g_SliceSelGui := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x80000", "SliceSelect")
    g_SliceSelGui.BackColor := g_CFG.MaskColor
    g_SliceSelGui.MarginX := 0
    g_SliceSelGui.MarginY := 0

    MouseHook_VirtualScreenBounds(&vx, &vy, &vw, &vh)
    g_SliceSelGui.Show(Format("x{} y{} w{} h{}", vx, vy, vw, vh))
    WinSetTransparent(g_CFG.MaskTransparency, g_SliceSelGui.Hwnd)

    ; ★ 选择模式下鼠标显示为十字指针（拦截 WM_SETCURSOR，避免移动时被重置回箭头）
    if !g_SliceCursorCb
        g_SliceCursorCb := CallbackCreate(SliceCursorProc, , 6)
    DllCall("comctl32\SetWindowSubclass", "Ptr", g_SliceSelGui.Hwnd, "Ptr", g_SliceCursorCb, "Ptr", 1, "Ptr", 0)
    SliceSetCursor(true)

    g_SliceSelRect := g_SliceSelGui.Add("Text", "x0 y0 w0 h0 Background" g_CFG.SelRectColor, "")

    SetTimer(SliceSelectTick, 20)
}

; ---- 十字指针 / 恢复默认指针 ----
SliceSetCursor(cross) {
    id := cross ? 32515 : 32512   ; IDC_CROSS / IDC_ARROW
    DllCall("SetCursor", "Ptr", DllCall("LoadCursor", "Ptr", 0, "Ptr", id, "Ptr"))
}

SliceCursorProc(hwnd, msg, wParam, lParam, uId, refData) {
    if (msg = 0x0020) {   ; WM_SETCURSOR
        SliceSetCursor(true)
        return 1
    }
    return DllCall("comctl32\DefSubclassProc", "Ptr", hwnd, "UInt", msg, "Ptr", wParam, "Ptr", lParam, "Ptr")
}

; ---- 轮询鼠标状态 ----
SliceSelectTick() {
    global g_SliceSelecting, g_SliceSelGui, g_SliceSelRect
    global g_SliceSelStartX, g_SliceSelStartY, g_SliceSelCurX, g_SliceSelCurY
    global g_SliceSelTargetHwnd, g_SliceDragging

    if !g_SliceSelecting
        return

    if MouseHook_IsEscapeDown() {
        CancelSliceSelect()
        return
    }

    MouseGetPos(&mx, &my)

    ; 左键刚按下
    if MouseHook_IsLButtonDown() && !g_SliceDragging {
        g_SliceDragging := true
        g_SliceSelStartX := mx
        g_SliceSelStartY := my
        g_SliceSelCurX := mx
        g_SliceSelCurY := my

        ; 临时隐藏遮罩，获取鼠标下方的真实窗口
        g_SliceSelGui.Hide()
        Sleep(50)
        MouseGetPos(&mx2, &my2, &targetHwnd)
        g_SliceSelTargetHwnd := targetHwnd
        scale := MouseHook_GetDpiScaleAtCursor()
        MouseHook_VirtualScreenBounds(&vx, &vy, &vw, &vh)

        g_SliceSelGui.Show(Format("x{} y{} w{} h{}",
            vx / scale, vy / scale, vw / scale, vh / scale))
        WinSetTransparent(g_CFG.MaskTransparency, g_SliceSelGui.Hwnd)
        SliceSetCursor(true)   ; 遮罩重新显示后立即恢复十字指针
    }

    ; 左键按住中，更新选择框
    if MouseHook_IsLButtonDown() && g_SliceDragging {
        g_SliceSelCurX := mx
        g_SliceSelCurY := my
        UpdateSelRect()
    }

    ; 左键刚释放
    if !MouseHook_IsLButtonDown() && g_SliceDragging {
        g_SliceDragging := false
        SetTimer(SliceSelectTick, 0)
        g_SliceSelecting := false

        g_SliceSelGui.Destroy()
        g_SliceSelGui := ""
        SliceSetCursor(false)   ; 选择完成，恢复默认指针

        x1 := Min(g_SliceSelStartX, g_SliceSelCurX)
        y1 := Min(g_SliceSelStartY, g_SliceSelCurY)
        x2 := Max(g_SliceSelStartX, g_SliceSelCurX)
        y2 := Max(g_SliceSelStartY, g_SliceSelCurY)
        w := x2 - x1
        h := y2 - y1

        if (w >= 10 && h >= 10 && g_SliceSelTargetHwnd) {
            CreateSliceWindow(g_SliceSelTargetHwnd, x1, y1, w, h)
        }
    }
}

CancelSliceSelect() {
    global g_SliceSelecting, g_SliceSelGui, g_SliceDragging

    SetTimer(SliceSelectTick, 0)
    g_SliceSelecting := false
    g_SliceDragging := false
    if IsObject(g_SliceSelGui) {
        g_SliceSelGui.Destroy()
        g_SliceSelGui := ""
    }
    SliceSetCursor(false)   ; 退出选择状态，恢复默认指针
}

; ============================================================
;  更新选择框
; ============================================================
UpdateSelRect() {
    global g_SliceSelStartX, g_SliceSelStartY, g_SliceSelCurX, g_SliceSelCurY
    global g_SliceSelRect, g_SliceSelGui

    scale := MouseHook_GetDpiScaleAtCursor()
    x1 := Min(g_SliceSelStartX, g_SliceSelCurX)
    y1 := Min(g_SliceSelStartY, g_SliceSelCurY)
    x2 := Max(g_SliceSelStartX, g_SliceSelCurX)
    y2 := Max(g_SliceSelStartY, g_SliceSelCurY)

    ; 用遮罩窗口的实际位置作为原点
    WinGetPos(&gx, &gy, &gw, &gh, "ahk_id " g_SliceSelGui.Hwnd)
    g_SliceSelRect.Move(
        (x1 - gx) / scale, (y1 - gy) / scale,
        (x2 - x1) / scale, (y2 - y1) / scale
    )
    WinSetTransparent(g_CFG.SelRectTransparency, g_SliceSelRect.Hwnd)
}

; ============================================================
;  创建切片窗口
; ============================================================
CreateSliceWindow(targetHwnd, screenX, screenY, w, h) {
    global g_SliceInstances, g_SliceSubclassCb, g_CFG

    dpiScale := MouseHook_GetDpiScale(targetHwnd)

    WinGetPos(&wx, &wy, , , "ahk_id " targetHwnd)
    relX := screenX - wx
    relY := screenY - wy

    bw := g_CFG.SliceBorderWidth

    sliceGui := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale +0x02000000", "WindowSlice")   ; +0x02000000 = WS_CLIPCHILDREN，父窗口不擦子控件区域
    sliceGui.BackColor := g_CFG.SliceBorderColor
    sliceGui.MarginX := 0
    sliceGui.MarginY := 0

    ; ★ 用原生 STATIC 控件承载画面，并通过消息子类化自行绘制：
    ;   WM_ERASEBKGND 直接返回"已处理"，杜绝背景擦成红色；
    ;   WM_PAINT 从内存位图 BitBlt 补画内容，系统任何重绘都不会露出红底。
    ;   （SS_BITMAP + STM_SETIMAGE 实测在此环境下控件只擦背景不画位图，故不用）
    ;   0x50000000 = WS_CHILD | WS_VISIBLE
    picHwnd := DllCall("CreateWindowEx", "UInt", 0, "Str", "STATIC", "Ptr", 0,
        "UInt", 0x50000000,
        "Int", bw, "Int", bw, "Int", w, "Int", h,
        "Ptr", sliceGui.Hwnd, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr")

    if !g_SliceSubclassCb
        g_SliceSubclassCb := CallbackCreate(SliceSubclassProc, , 6)
    DllCall("comctl32\SetWindowSubclass", "Ptr", picHwnd, "Ptr", g_SliceSubclassCb, "Ptr", 1, "Ptr", 0)

    sliceGui.Show(Format("x{} y{} w{} h{}",
        screenX, screenY,
        w + bw * 2, h + bw * 2))
    ; ★ 强制去除窗口圆角（解决顶部空白问题）
    try {
        ; DWMWA_WINDOW_CORNER_PREFERENCE = 33
        ; DWMWCP_DONOTROUND = 1
        preference := 1
        DllCall("dwmapi\DwmSetWindowAttribute"
            , "Ptr", sliceGui.Hwnd
            , "Int", 33
            , "Int*", preference
            , "Int", 4)
    }

    data := {
        targetHwnd: targetHwnd,
        relX: relX, relY: relY,       ; 源区域在目标窗口中的物理偏移
        srcW: w, srcH: h,             ; 源尺寸（固定不变）
        physW: w, physH: h,           ; 当前内容区物理尺寸（缩放后改变）
        bw: bw,
        gui: sliceGui, picHwnd: picHwnd,
        picHdc: 0, memDc: 0, bitmap: 0,
        ; 缩放状态
        bitmapW: 0, bitmapH: 0,       ; ★ 当前位图的实际尺寸，用于判断是否需要重建
        isResizable: true,
        aspectRatio: (w + bw * 2) / (h + bw * 2),   ; ★ 初始宽高比（含边框）
        ; 保活（假最小化）状态
        keepAlive: false,             ; 默认关闭：不干预目标的最小化
        offscreen: false,             ; 目标是否已被"移出屏幕"保活
        normalX: 0, normalY: 0,       ; 目标被移出前的正常位置（物理像素）
        normalW: 0, normalH: 0,
        wasMaximized: false,          ; 移出前是否为最大化状态
        puntPending: false,           ; 已排队"假最小化"，等最小化动画走完再执行
        sawBackground: false,         ; 移出后是否观察到目标曾失去前台（防止误判重新激活）
        offscreenAt: 0,               ; 移出的时刻（毫秒），用于还原前的冷却
    }

    ; ★ 先登记再初始化：InitSliceGDI 触发首次重绘时，子类化回调需要能查到 data
    g_SliceInstances[sliceGui.Hwnd] := data
    InitSliceGDI(data)

    sliceGui.OnEvent("Escape", (*) => CloseSlice(sliceGui.Hwnd))

    ; ★ 让系统原生处理拖动和缩放
    style := DllCall("GetWindowLongPtr", "Ptr", sliceGui.Hwnd, "Int", -16, "Ptr")
    style |= 0x40000   ; WS_THICKFRAME
    DllCall("SetWindowLongPtr", "Ptr", sliceGui.Hwnd, "Int", -16, "Ptr", style)

    SetTimer(RefreshAllSlices, 30)
    ; ★ 必须调用，否则钩子永远不装
    EnsureSliceWheelHook()
}

; ============================================================
;  ★ 全局消息处理
;  WM_NCCALCSIZE：去掉 WS_THICKFRAME 带来的系统边框
;  WM_NCHITTEST：告诉系统鼠标在哪个方向，让系统接管拖动/缩放
;  WM_SIZE：系统缩放完窗口后，同步更新 Picture 控件尺寸
; ============================================================
OnMessage(0x0083, WM_NCCALCSIZE)   ; WM_NCCALCSIZE
OnMessage(0x0084, WM_NCHITTEST)    ; WM_NCHITTEST
OnMessage(0x0005, WM_SIZE)         ; WM_SIZE
OnMessage(0x0214, WM_SIZING)   ; WM_SIZING
OnMessage(0x00A5, WM_NCRBUTTONUP)  ; 右键单击切片（客户区被识别为标题栏 → 走非客户区消息）
OnMessage(0x0205, WM_RBUTTONUP)    ; 兜底：客户区右键

; ============================================================
;  ★ 内容控件的消息子类化
;  WM_ERASEBKGND：返回已处理 → 系统不再用红色 BackColor 擦除，红色闪烁的根源被切断
;  WM_PAINT     ：从内存位图补画 → 任何系统重绘（遮挡恢复、屏幕外移入）都立即有内容
;  WM_NCHITTEST ：返回 HTTRANSPARENT → 命中测试穿透到父窗口，保持拖动/边缘缩放
; ============================================================
SliceSubclassProc(hwnd, msg, wParam, lParam, uId, refData) {
    global g_SliceInstances

    if (msg = 0x0014)   ; WM_ERASEBKGND
        return 1

    if (msg = 0x000F) { ; WM_PAINT
        data := 0
        for h, d in g_SliceInstances {
            if (d.picHwnd = hwnd) {
                data := d
                break
            }
        }
        ps := Buffer(72, 0)   ; PAINTSTRUCT (x64)
        hdc := DllCall("BeginPaint", "Ptr", hwnd, "Ptr", ps, "Ptr")
        if (data && data.memDc && data.bitmapW > 0 && data.bitmapH > 0)
            DllCall("BitBlt", "Ptr", hdc, "Int", 0, "Int", 0,
                "Int", data.bitmapW, "Int", data.bitmapH,
                "Ptr", data.memDc, "Int", 0, "Int", 0, "UInt", 0x00CC0020)
        DllCall("EndPaint", "Ptr", hwnd, "Ptr", ps)
        return 0
    }

    if (msg = 0x0084)   ; WM_NCHITTEST
        return -1       ; HTTRANSPARENT

    return DllCall("comctl32\DefSubclassProc", "Ptr", hwnd, "UInt", msg, "Ptr", wParam, "Ptr", lParam, "Ptr")
}

WM_NCCALCSIZE(wParam, lParam, msg, hwnd) {
    global g_SliceInstances
    ; 只处理切片窗口
    if !IsSet(g_SliceInstances) || !g_SliceInstances.Has(hwnd)
        return    ; 不返回值 → 让 AHK 走默认处理
    if wParam
        return 0  ; wParam=TRUE：客户区=整个窗口
    ; wParam=FALSE：不处理，走默认
}
WM_NCHITTEST(wParam, lParam, msg, hwnd) {
    global g_SliceInstances, g_CFG
    global HTLEFT, HTRIGHT, HTTOP, HTTOPLEFT, HTTOPRIGHT
    global HTBOTTOM, HTBOTTOMLEFT, HTBOTTOMRIGHT, HTCAPTION

    if !g_SliceInstances.Has(hwnd)
        return

    ; lParam 低16位=x，高16位=y（屏幕物理坐标）
    x := (lParam & 0xFFFF)
    y := ((lParam >> 16) & 0xFFFF)
    if (x > 32767)
        x -= 65536
    if (y > 32767)
        y -= 65536

    WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " hwnd)
    relX := x - wx
    relY := y - wy

    grip := g_CFG.ResizeGrip
    onL := relX < grip
    onR := relX >= ww - grip
    onT := relY < grip
    onB := relY >= wh - grip

    if (onT && onL)
        return HTTOPLEFT
    if (onT && onR)
        return HTTOPRIGHT
    if (onB && onL)
        return HTBOTTOMLEFT
    if (onB && onR)
        return HTBOTTOMRIGHT
    if (onL)
        return HTLEFT
    if (onR)
        return HTRIGHT
    if (onT)
        return HTTOP
    if (onB)
        return HTBOTTOM

    return HTCAPTION
}

; ★ 系统缩放窗口后，同步更新 Picture 控件尺寸（不做位图重建，避免卡顿）
WM_SIZE(wParam, lParam, msg, hwnd) {
    global g_SliceInstances

    if !IsSet(g_SliceInstances) || !g_SliceInstances.Has(hwnd)
        return

    data := g_SliceInstances[hwnd]

    ; lParam 客户区
    lw := (lParam & 0xFFFF)
    lh := ((lParam >> 16) & 0xFFFF)
    if (lw > 32767)
        lw -= 65536
    if (lh > 32767)
        lh -= 65536

    ; 窗口外框
    WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " hwnd)

    ; 立即用 lParam 更新（旧逻辑）
    if (lw >= 1 && lh >= 1) {
        bw := data.bw
        data.physW := lw - bw * 2
        data.physH := lh - bw * 2
        if (data.physW < 1)
            data.physW := 1
        if (data.physH < 1)
            data.physH := 1
        ; SWP_NOZORDER | SWP_NOACTIVATE
        DllCall("SetWindowPos", "Ptr", data.picHwnd, "Ptr", 0,
            "Int", bw, "Int", bw, "Int", data.physW, "Int", data.physH,
            "UInt", 0x0004 | 0x0010)
        ; ★ 同步重建位图：只把旧画面拉伸到新尺寸（纯内存 StretchBlt，无 PrintWindow 抓取），
        ;   保证窗口几何与画面同帧变化 → 无红底、无跳变。
        ;   高清内容仍由 30ms 定时器 RefreshSlice 补齐，用户无感知。
        if (data.bitmapW != data.physW || data.bitmapH != data.physH)
            RebuildSliceBitmap(data)
    }
}

; ============================================================
;  WM_SIZING：按住 Ctrl 时，等比例缩放
;  wParam = 拖拽边缘代码（WMSZ_*）
;  lParam = 指向 RECT 的指针（系统给出的新窗口矩形，可改）
; ============================================================
WM_SIZING(wParam, lParam, msg, hwnd) {
    global g_SliceInstances

    if !IsSet(g_SliceInstances) || !g_SliceInstances.Has(hwnd)
        return

    ; 只处理按住 Ctrl 的情况
    if !MouseHook_IsCtrlDown()
        return

    data := g_SliceInstances[hwnd]

    ; 读取系统给的新矩形（屏幕物理坐标）
    left := NumGet(lParam, 0, "Int")
    top := NumGet(lParam, 4, "Int")
    right := NumGet(lParam, 8, "Int")
    bottom := NumGet(lParam, 12, "Int")

    ; 目标宽高比 = 初始内容宽高比（含边框的窗口比例）
    ; 用 data 里记录的初始尺寸
    if !data.HasProp("aspectRatio") || data.aspectRatio <= 0 {
        ; 没记录过 → 用当前窗口尺寸作为基准
        WinGetPos(&cx, &cy, &cw, &ch, "ahk_id " hwnd)
        if (cw < 1 || ch < 1)
            return
        data.aspectRatio := cw / ch
    }

    ratio := data.aspectRatio

    ; 系统给的新窗口宽高
    newW := right - left
    newH := bottom - top

    ; 根据 wParam 判断是"改宽为主"还是"改高为主"
    ; WMSZ_LEFT=1, WMSZ_RIGHT=2, WMSZ_TOP=3, WMSZ_TOPLEFT=4,
    ; WMSZ_TOPRIGHT=5, WMSZ_BOTTOM=6, WMSZ_BOTTOMLEFT=7, WMSZ_BOTTOMRIGHT=8
    ; 左右边缘 → 以宽度为准算高度；上下边缘 → 以高度为准算宽度
    if (wParam = 1 || wParam = 2) {
        ; 左右：按宽度算高度
        newH := Round(newW / ratio)
    } else if (wParam = 3 || wParam = 6) {
        ; 上下：按高度算宽度
        newW := Round(newH * ratio)
    } else {
        ; 四角：取变化的较大者
        if (newW / newH > ratio)
            newH := Round(newW / ratio)
        else
            newW := Round(newH * ratio)
    }

    ; 根据 wParam 决定从哪一边固定，重新计算矩形
    switch wParam {
        case 1:  ; WMSZ_LEFT
            left := right - newW
            top := bottom - newH
        case 2:  ; WMSZ_RIGHT
            right := left + newW
            bottom := top + newH
        case 3:  ; WMSZ_TOP
            right := left + newW
            top := bottom - newH
        case 4:  ; WMSZ_TOPLEFT
            left := right - newW
            top := bottom - newH
        case 5:  ; WMSZ_TOPRIGHT
            right := left + newW
            top := bottom - newH
        case 6:  ; WMSZ_BOTTOM
            left := right - newW
            bottom := top + newH
        case 7:  ; WMSZ_BOTTOMLEFT
            left := right - newW
            bottom := top + newH
        case 8:  ; WMSZ_BOTTOMRIGHT
            right := left + newW
            bottom := top + newH
    }

    ; 写回 lParam
    NumPut("Int", left, lParam, 0)
    NumPut("Int", top, lParam, 4)
    NumPut("Int", right, lParam, 8)
    NumPut("Int", bottom, lParam, 12)

    ; 告诉系统"我已处理"，用新矩形
    return true
}

global g_SliceWheelHookId := 0

EnsureSliceWheelHook() {
    global g_SliceWheelHookId
    if g_SliceWheelHookId
        return
    ; 只在 Ctrl 按下时把滚轮交给 OnSliceWheel
    g_SliceWheelHookId := MouseHook_OnWheel("SliceWheelZoom", OnSliceWheel, "ctrl")
}

OnSliceWheel(nCode, wParam, lParam) {
    global g_SliceInstances

    MouseHook_GetCursorPos(&mx, &my)

    target := 0
    for h, data in g_SliceInstances {
        if !WinExist("ahk_id " h)
            continue
        WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " h)
        if (mx >= wx && mx < wx + ww && my >= wy && my < wy + wh) {
            target := h
            break
        }
    }
    if !target
        return false

    steps := MouseHook_WheelSteps(lParam)
    if (steps = 0)
        return false

    ResizeSliceByWheel(target, steps)
    return true
}

; 按滚轮步数等比例缩放切片窗口（委托给通用组件）
ResizeSliceByWheel(hwnd, steps) {
    global g_SliceInstances

    if !g_SliceInstances.Has(hwnd)
        return
    data := g_SliceInstances[hwnd]

    MouseHook_ResizeWindowByWheelSteps(hwnd, steps, {
        MinW: data.bw * 2 + 20,
        MinH: data.bw * 2 + 20,
        AspectRatio: data.aspectRatio,
        Anchor: "topleft",   ; ★ 缩放时左上角固定不动
    })
}

; ============================================================
;  右键菜单：切换"保活"（默认关闭）
;  保活开启后，目标被最小化时改为"假最小化"：还原窗口并移出屏幕外，
;  使其保持 WS_VISIBLE 继续渲染，PrintWindow 才能持续拿到新帧。
; ============================================================
WM_NCRBUTTONUP(wParam, lParam, msg, hwnd) {
    global g_SliceInstances
    if !IsSet(g_SliceInstances) || !g_SliceInstances.Has(hwnd)
        return
    SliceShowMenu(hwnd)
    return 0
}

WM_RBUTTONUP(wParam, lParam, msg, hwnd) {
    global g_SliceInstances
    if !IsSet(g_SliceInstances) || !g_SliceInstances.Has(hwnd)
        return
    SliceShowMenu(hwnd)
    return 0
}

SliceShowMenu(hwnd) {
    global g_SliceInstances
    if !g_SliceInstances.Has(hwnd)
        return
    data := g_SliceInstances[hwnd]

    m := Menu()
    m.Add("保活（最小化后仍刷新）：" (data.keepAlive ? "开" : "关"), (*) => SliceToggleKeepAlive(hwnd))
    m.Add()
    m.Add("关闭切片", (*) => CloseSlice(hwnd))
    m.Show()
}

SliceToggleKeepAlive(hwnd) {
    global g_SliceInstances
    if !g_SliceInstances.Has(hwnd)
        return
    data := g_SliceInstances[hwnd]
    data.keepAlive := !data.keepAlive

    if data.keepAlive {
        EnsureSliceKeepAliveHook()
        SliceKeepAliveSamplePos(data)     ; 先记下当前正常位置
        ToolTip("保活已开启：目标最小化后会移出屏幕继续渲染`n再次激活该窗口时自动移回原位")
    } else {
        SliceKeepAliveRestore(data)       ; 若当前正被移出屏幕，先移回
        ToolTip("保活已关闭：目标最小化后切片将停止刷新")
    }
    SetTimer((*) => ToolTip(), -1800)
}

; ---- 事件钩子：捕获目标窗口的"开始最小化" ----
EnsureSliceKeepAliveHook() {
    global g_SliceKeepAliveHook, g_SliceKeepAliveCb
    if g_SliceKeepAliveHook
        return
    if !g_SliceKeepAliveCb
        g_SliceKeepAliveCb := CallbackCreate(SliceKeepAliveEvent, , 7)
    ; EVENT_SYSTEM_MINIMIZESTART=0x0016, WINEVENT_OUTOFCONTEXT=0x0000
    g_SliceKeepAliveHook := DllCall("SetWinEventHook",
        "UInt", 0x0016, "UInt", 0x0016, "Ptr", 0,
        "Ptr", g_SliceKeepAliveCb, "UInt", 0, "UInt", 0,
        "UInt", 0x0000, "Ptr")
}

RemoveSliceKeepAliveHook() {
    global g_SliceKeepAliveHook
    if !g_SliceKeepAliveHook
        return
    DllCall("UnhookWinEvent", "Ptr", g_SliceKeepAliveHook)
    g_SliceKeepAliveHook := 0
}

SliceKeepAliveEvent(hWinEventHook, event, hwnd, idObject, idChild, dwEventThread, dwmsEventTime) {
    global g_SliceInstances
    if (event != 0x0016)      ; 只处理 EVENT_SYSTEM_MINIMIZESTART
        return
    if (idObject != 0)        ; OBJID_WINDOW
        return
    for h, d in g_SliceInstances {
        if (d.keepAlive && d.targetHwnd = hwnd) {
            SliceKeepAliveSchedulePunt(d)
            return
        }
    }
}

; ---- 排队"假最小化"：等最小化动画结束、系统完成焦点切换后再动手 ----
;      立即动手会和"最小化"抢同一帧，前台判定会把刚移走的窗口又拉回来
SliceKeepAliveSchedulePunt(data) {
    if (data.offscreen || data.puntPending)
        return
    data.puntPending := true
    SetTimer(() => SliceKeepAlivePunt(data), -150)
}

; ---- 记录目标窗口的正常位置（最小化后再取会失真，必须提前记） ----
SliceKeepAliveSamplePos(data) {
    hwnd := data.targetHwnd
    if !WinExist("ahk_id " hwnd)
        return
    if DllCall("IsIconic", "Ptr", hwnd, "Int")
        return
    WinGetPos(&x, &y, &w, &h, "ahk_id " hwnd)
    if (w <= 0 || h <= 0)
        return
    data.normalX := x, data.normalY := y
    data.normalW := w, data.normalH := h
    data.wasMaximized := DllCall("IsZoomed", "Ptr", hwnd, "Int") ? true : false
}

; ---- 每帧检查（30ms 定时器里调用）：最小化→移出屏幕；被激活→移回原位 ----
SliceKeepAliveWatch(data) {
    hwnd := data.targetHwnd
    if data.offscreen {
        fg := DllCall("GetForegroundWindow", "Ptr")
        if (fg != hwnd) {
            ; 目标已经失去前台：此后才允许把"重新成为前台"当作用户激活
            data.sawBackground := true
            return
        }
        ; 目标重新成为前台（任务栏 / Alt+Tab）→ 移回原位。
        ; 必须"曾经离开前台 + 过了冷却期"，否则最小化瞬间的残留前台状态会把它立刻拉回来
        if (data.sawBackground && (A_TickCount - data.offscreenAt > 300)) {
            SliceKeepAliveRestore(data)
        }
        return
    }
    if DllCall("IsIconic", "Ptr", hwnd, "Int") {
        ; 兜底：事件钩子没装/没收到时，轮询也走同一套排队逻辑
        SliceKeepAliveSchedulePunt(data)
        return
    }
    SliceKeepAliveSamplePos(data)
}

; ---- 假最小化：还原窗口（不抢焦点）后移到虚拟桌面之外 ----
SliceKeepAlivePunt(data) {
    global g_SliceInstances
    data.puntPending := false

    ; 切片已关闭 / 目标已不存在 → 什么都不做
    if !g_SliceInstances.Has(data.gui.Hwnd)
        return
    hwnd := data.targetHwnd
    if !WinExist("ahk_id " hwnd) || data.offscreen
        return
    ; 已经不再最小化（用户又手动还原了）→ 不干预
    if !DllCall("IsIconic", "Ptr", hwnd, "Int")
        return

    ; 没采到过位置（例如刚开保活就最小化）→ 先还原再采样
    if (data.normalW <= 0 || data.normalH <= 0) {
        DllCall("ShowWindow", "Ptr", hwnd, "Int", 4, "Ptr")   ; SW_SHOWNOACTIVATE
        SliceKeepAliveSamplePos(data)
        if (data.normalW <= 0 || data.normalH <= 0)
            return
    }

    ; ★ 先给窗口加上 DWM 遮罩：还原动画期间窗口不可见，用户看不到"弹回来"
    SliceCloakWindow(hwnd, true)

    ; 取消最小化；最大化窗口必须先还原成普通尺寸才能移出屏幕
    if data.wasMaximized
        DllCall("ShowWindow", "Ptr", hwnd, "Int", 9, "Ptr")   ; SW_RESTORE
    else
        DllCall("ShowWindow", "Ptr", hwnd, "Int", 4, "Ptr")   ; SW_SHOWNOACTIVATE

    ; 移出虚拟桌面可视范围（保持原尺寸，源区域偏移不变）
    MouseHook_VirtualScreenBounds(&vx, &vy, &vw, &vh)
    offX := vx + vw + 100
    offY := vy
    DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0,
        "Int", offX, "Int", offY, "Int", 0, "Int", 0,
        "UInt", 0x0001 | 0x0004 | 0x0010 | 0x0200)   ; NOSIZE|NOZORDER|NOACTIVATE|NOOWNERZORDER

    ; ★ 注意：窗口处于 DWM 遮罩状态时 AHK 的 WinGetPos 会报"Target window not found"
    ;   （AHK 忽略 cloaked 窗口），这里必须用 GetWindowRect 直接取矩形
    rect := Buffer(16, 0)
    DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", rect)
    px := NumGet(rect, 0, "Int")
    moved := (px >= vx + vw)

    ; ★ 取消遮罩：此时窗口已经在屏幕外，重新参与 DWM 合成（切片才能继续拿到新帧）
    SliceCloakWindow(hwnd, false)

    if moved {
        data.offscreen := true
        data.sawBackground := false        ; 复位：只有观察到它先离开前台，才允许还原
        data.offscreenAt := A_TickCount
    } else {
        ; 移动失败（应用自己纠正位置等）→ 尊重用户操作，重新最小化，切片会静止
        DllCall("ShowWindow", "Ptr", hwnd, "Int", 6, "Ptr")   ; SW_MINIMIZE
        ToolTip("该窗口无法移到屏幕外，保活对它无效")
        SetTimer((*) => ToolTip(), -1500)
    }
}

; ---- DWM 遮罩（DWMWA_CLOAKING=13）：遮住窗口但不通知应用，还原时不闪屏 ----
SliceCloakWindow(hwnd, cloaked) {
    v := cloaked ? 1 : 0
    try DllCall("dwmapi\DwmSetWindowAttribute",
        "Ptr", hwnd, "Int", 13, "Int*", v, "Int", 4)
}

; ---- 移回原位 ----
SliceKeepAliveRestore(data) {
    hwnd := data.targetHwnd
    if !data.offscreen
        return
    data.offscreen := false
    data.sawBackground := false
    data.offscreenAt := 0
    if !WinExist("ahk_id " hwnd)
        return
    if (data.normalW > 0 && data.normalH > 0)
        DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0,
            "Int", data.normalX, "Int", data.normalY,
            "Int", data.normalW, "Int", data.normalH,
            "UInt", 0x0004 | 0x0010)   ; NOZORDER|NOACTIVATE
    if data.wasMaximized
        DllCall("ShowWindow", "Ptr", hwnd, "Int", 3, "Ptr")   ; SW_MAXIMIZE
}

; ============================================================
;  GDI 初始化 / 重建
; ============================================================
InitSliceGDI(data) {
    data.picHdc := DllCall("GetDC", "Ptr", data.picHwnd, "Ptr")
    data.memDc := DllCall("CreateCompatibleDC", "Ptr", data.picHdc, "Ptr")
    RebuildSliceBitmap(data)
}

RebuildSliceBitmap(data) {
    oldBmp := data.bitmap
    oldW := data.bitmapW
    oldH := data.bitmapH

    newBmp := DllCall("CreateCompatibleBitmap", "Ptr", data.picHdc,
        "Int", data.physW, "Int", data.physH, "Ptr")
    if !newBmp
        return

    ; ★ 把旧画面拉伸到新位图（缩放过程中画面跟随窗口同步变化，无跳变）
    if (oldBmp && oldW > 0 && oldH > 0) {
        tmpDc := DllCall("CreateCompatibleDC", "Ptr", data.picHdc, "Ptr")
        oldTmp := DllCall("SelectObject", "Ptr", tmpDc, "Ptr", newBmp, "Ptr")
        DllCall("SetStretchBltMode", "Ptr", tmpDc, "Int", 4)   ; HALFTONE
        DllCall("SetBrushOrgEx", "Ptr", tmpDc, "Int", 0, "Int", 0, "Ptr", 0)
        DllCall("StretchBlt",
            "Ptr", tmpDc, "Int", 0, "Int", 0, "Int", data.physW, "Int", data.physH,
            "Ptr", data.memDc, "Int", 0, "Int", 0, "Int", oldW, "Int", oldH,
            "UInt", 0x00CC0020)   ; SRCCOPY
        ; ★ 必须先换出 newBmp：位图仍被 tmpDc 占用时，下面的 SelectObject(memDc)
        ;   会静默失败（同一张位图不能同时选入两个 DC），DeleteDC 也会失败
        DllCall("SelectObject", "Ptr", tmpDc, "Ptr", oldTmp, "Ptr")
        DllCall("DeleteDC", "Ptr", tmpDc)
    }

    ; memDc 换绑新位图（换绑后 oldBmp 自动解绑，方可安全删除）
    oldMemBmp := DllCall("SelectObject", "Ptr", data.memDc, "Ptr", newBmp, "Ptr")

    if oldBmp
        DllCall("DeleteObject", "Ptr", oldBmp)

    data.bitmap := newBmp
    data.bitmapW := data.physW
    data.bitmapH := data.physH

    ; 立即让控件按新位图重绘（子类化回调里 BitBlt，不擦背景）
    DllCall("RedrawWindow", "Ptr", data.picHwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x0121)
}

; ============================================================
;  刷新抓图
; ============================================================
RefreshAllSlices() {
    global g_SliceInstances
    for hwnd, data in g_SliceInstances
        RefreshSlice(data)
}

RefreshSlice(data) {
    if !WinExist("ahk_id " data.targetHwnd) {
        CloseSlice(data.gui.Hwnd)
        return
    }

    ; ★ 保活：最小化 → 移出屏幕继续渲染；被激活 → 移回原位
    if data.keepAlive
        SliceKeepAliveWatch(data)

    ; ★ 位图尺寸兜底检查（WM_SIZE 已同步重建，这里只是保险）
    if (data.bitmapW != data.physW || data.bitmapH != data.physH)
        RebuildSliceBitmap(data)

    ; 抓整个目标窗口到临时 DC
    WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " data.targetHwnd)
    targetDc := DllCall("GetDC", "Ptr", data.targetHwnd, "Ptr")
    tmpDc := DllCall("CreateCompatibleDC", "Ptr", targetDc, "Ptr")
    tmpBmp := DllCall("CreateCompatibleBitmap", "Ptr", targetDc, "Int", ww, "Int", wh, "Ptr")
    oldTmp := DllCall("SelectObject", "Ptr", tmpDc, "Ptr", tmpBmp, "Ptr")

    DllCall("PrintWindow", "Ptr", data.targetHwnd, "Ptr", tmpDc, "UInt", 0x2)

    ; 源区域 srcW×srcH 拉伸到当前内容区 physW×physH
    DllCall("SetStretchBltMode", "Ptr", data.memDc, "Int", 4)   ; HALFTONE
    DllCall("SetBrushOrgEx", "Ptr", data.memDc, "Int", 0, "Int", 0, "Ptr", 0)

    DllCall("StretchBlt",
        "Ptr", data.memDc, "Int", 0, "Int", 0, "Int", data.physW, "Int", data.physH,
        "Ptr", tmpDc,
        "Int", data.relX, "Int", data.relY, "Int", data.srcW, "Int", data.srcH,
        "UInt", 0x00CC0020)   ; SRCCOPY

    ; 位图已挂在控件上，通知控件重绘（不擦除背景，防闪烁）
    ; RDW_INVALIDATE | RDW_NOERASE | RDW_UPDATENOW
    DllCall("RedrawWindow", "Ptr", data.picHwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x0121)

    DllCall("SelectObject", "Ptr", tmpDc, "Ptr", oldTmp, "Ptr")
    DllCall("DeleteObject", "Ptr", tmpBmp)
    DllCall("DeleteDC", "Ptr", tmpDc)
    DllCall("ReleaseDC", "Ptr", data.targetHwnd, "Ptr", targetDc)
}

; ============================================================
;  关闭
; ============================================================
CloseSlice(hwnd) {
    global g_SliceInstances

    if !g_SliceInstances.Has(hwnd)
        return
    data := g_SliceInstances[hwnd]

    ; ★ 若目标仍被"移出屏幕"保活，先移回原位，避免窗口留在屏幕外
    if (data.keepAlive && data.offscreen)
        SliceKeepAliveRestore(data)

    ; memDc 换出业务位图（选入库存空位图），再删
    if (data.memDc && data.bitmap)
        DllCall("SelectObject", "Ptr", data.memDc,
            "Ptr", DllCall("GetStockObject", "Int", 7, "Ptr"), "Ptr")   ; NULL_BITMAP
    if data.bitmap
        DllCall("DeleteObject", "Ptr", data.bitmap)
    if data.memDc
        DllCall("DeleteDC", "Ptr", data.memDc)
    if data.picHdc
        DllCall("ReleaseDC", "Ptr", data.picHwnd, "Ptr", data.picHdc)

    try data.gui.Destroy()
    g_SliceInstances.Delete(hwnd)

    if g_SliceInstances.Count = 0 {
        SetTimer(RefreshAllSlices, 0)

        ; ★ 注销滚轮缩放钩子
        global g_SliceWheelHookId
        if g_SliceWheelHookId {
            MouseHook_Unregister(g_SliceWheelHookId)
            g_SliceWheelHookId := 0
        }

        ; ★ 注销保活事件钩子
        RemoveSliceKeepAliveHook()
    }
}
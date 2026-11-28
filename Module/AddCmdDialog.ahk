; ============================================================
;  AddCmdDialog.ahk - 添加 / 修改 命令到书签 Tab
; ============================================================
#Requires AutoHotkey v2.0

; 返回 { name, cmd, tags[], single } 或 ""（取消）
; existTags: 现有全部标签（用于显示可选）
; prefill:   { name, cmd, tags, single } 预填
; editIndex: 0 = 新增；> 0 = 修改（用于标题显示）
ShowAddCmdDialog(existTags, prefill, editIndex := 0) {
    title := (editIndex > 0) ? "修改书签" : "添加到书签"

    dlg := Gui("+AlwaysOnTop -MaximizeBox -MinimizeBox", title)
    dlg.SetFont("s10", "Microsoft YaHei UI")
    dlg.MarginX := 16
    dlg.MarginY := 12

    ; ---------- 名称 ----------
    dlg.Add("Text", "xm w80", "名称：")
    edName := dlg.Add("Edit", "x+10 yp-3 w320", prefill.name)

    ; ---------- 命令 ----------
    dlg.Add("Text", "xm y+10 w80", "命令：")
    edCmd := dlg.Add("Edit", "x+10 yp-3 w320", prefill.cmd)

    ; ---------- 标签 ----------
    dlg.Add("Text", "xm y+10 w80", "标签：")
    edTags := dlg.Add("Edit", "x+10 yp-3 w320", JoinTags(prefill.tags))
    dlg.Add("Text", "xm y+4 cGray", "多个标签用逗号分隔")

    ; ---------- 已有标签 ----------
    if (existTags.Length > 0) {
        dlg.Add("Text", "xm y+10", "已有标签（点击添加）：")

        perRow := 6
        for i, t in existTags {
            if (Mod(i - 1, perRow) = 0) {
                opt := "xm y+4 w80 h22 Center 0x200 BackgroundEEEEEE"
            } else {
                opt := "x+4 yp w80 h22 Center 0x200 BackgroundEEEEEE"
            }
            btn := dlg.Add("Text", opt, t)
            btn.OnEvent("Click", MakeTagAdder(edTags, t))
        }
    }

    ; ---------- 单实例 ----------
    dlg.Add("Text", "xm y+16 w80", "单实例：")
    cbSingle := dlg.Add("CheckBox", "x+10 yp-3 Checked", "已运行则不重复启动")
    cbSingle.Value := prefill.HasProp("single") && prefill.single ? 1 : 0

    ; ---------- 按钮（水平居中）----------
    btnW := 100, btnH := 30, btnGap := 10
    totalW := btnW + btnGap + btnW
    contentW := 16 + 80 + 10 + 320 + 16
    startX := (contentW - totalW) // 2

    btnOK := dlg.Add("Button", "x" . startX . " y+20 w" . btnW . " h" . btnH . " Default", "确定")
    btnCancel := dlg.Add("Button", "x+" . btnGap . " yp w" . btnW . " h" . btnH, "取消")

    result := ""
    btnOK.OnEvent("Click", (*) => (
        result := {
            name: Trim(edName.Value),
            cmd: Trim(edCmd.Value),
            tags: SplitTags(edTags.Value),
            single: cbSingle.Value
        },
        dlg.Destroy()
    ))
    btnCancel.OnEvent("Click", (*) => dlg.Destroy())
    dlg.OnEvent("Escape", (*) => dlg.Destroy())

    dlg.Show()
    WinWaitClose dlg.Hwnd
    return result
}

MakeTagAdder(edTags, t) {
    return (*) => (
        cur := Trim(edTags.Value),
        cur := (cur = "" ? t : cur . "," . t),
        edTags.Value := cur
    )
}

JoinTags(tags) {
    out := ""
    for i, t in tags
        out .= (i > 1 ? "," : "") . t
    return out
}

SplitTags(s) {
    arr := []
    for p in StrSplit(s, ",") {
        p := Trim(p)
        if (p != "")
            arr.Push(p)
    }
    return arr
}
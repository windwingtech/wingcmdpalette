; ============================================================
;  Config.ahk - 书签配置读写（JSON）
; ============================================================
#Requires AutoHotkey v2.0

global CONFIG_FILE := A_ScriptDir "\commands.json"

; 读取配置，返回数组 [{name, cmd, tags, single}, ...]
LoadConfig() {
    global CONFIG_FILE
    if !FileExist(CONFIG_FILE) {
        return []
    }
    text := FileRead(CONFIG_FILE, "UTF-8")
    return ParseCommands(text)
}

SaveConfig(cmds) {
    global CONFIG_FILE

    ; 确保目录存在
    SplitPath(CONFIG_FILE, , &dir)
    if !DirExist(dir) {
        DirCreate(dir)
    }

    LB := Chr(123)   ; {
    RB := Chr(125)   ; }

    out := LB . "`n  " . JsonStr("commands") . ": [`n"
    for i, c in cmds {
        tagsJson := "["
        for j, t in c.tags {
            tagsJson .= (j > 1 ? "," : "") . JsonStr(t)
        }
        tagsJson .= "]"

        singleStr := (c.HasProp("single") && c.single) ? "true" : "false"

        ; ========== 新增：处理 hot‑key 字段 ==========
        hotkeyPart := ""
        if (c.HasProp("hotkey") && c["hotkey"] != "") {
            hotkeyPart := ", " . JsonStr("hotkey") . ": " . JsonStr(c["hotkey"])
        }

        out .= "    " . LB
            . " " . JsonStr("name") . ": " . JsonStr(c.name)
            . ", " . JsonStr("cmd") . ": " . JsonStr(c.cmd)
            . ", " . JsonStr("tags") . ": " . tagsJson
            . ", " . JsonStr("single") . ": " . singleStr
            . hotkeyPart    ; 有hot‑key才追加这一段
            . " " . RB
            . (i < cmds.Length ? "," : "") . "`n"
    }
    out .= "  ]`n" . RB . "`n"

    if FileExist(CONFIG_FILE) {
        FileDelete(CONFIG_FILE)
    }
    FileAppend(out, CONFIG_FILE, "UTF-8")
}

JsonStr(s) {
    Q := Chr(34)   ; "
    BS := Chr(92)   ; \

    s := StrReplace(s, BS, BS . BS)   ; \  -> \\
    s := StrReplace(s, Q, BS . Q)    ; "  -> \"
    s := StrReplace(s, "`n", BS . "n")  ; 换行 -> \n
    s := StrReplace(s, "`r", BS . "r")  ; 回车 -> \r
    s := StrReplace(s, "`t", BS . "t")  ; Tab  -> \t
    return Q . s . Q
}

; ============================================================
;  简单 JSON 解析（只针对本文件结构）
; ============================================================
ParseCommands(text) {
    cmds := []

    QUOTE   := Chr(34)
    LB      := Chr(123)   ; {
    RB      := Chr(125)   ; }
    LBK     := Chr(91)    ; [
    RBK     := Chr(93)    ; ]
    BKSLASH := Chr(92)

    ; 定位 "commands" 后的 '['，把范围限定在数组内
    keyPos := InStr(text, QUOTE . "commands" . QUOTE)
    if !keyPos {
        return cmds
    }
    arrStart := InStr(text, LBK, , keyPos)
    if !arrStart {
        return cmds
    }

    ; 找数组的结束 ']'（按括号深度）
    depthArr := 1
    arrEnd := arrStart + 1
    len := StrLen(text)
    inQuotes := false
    escape := false
    while (arrEnd <= len) {
        ch := SubStr(text, arrEnd, 1)
        if inQuotes {
            if escape {
                escape := false
            } else if (ch = BKSLASH) {
                escape := true
            } else if (ch = QUOTE) {
                inQuotes := false
            }
        } else {
            if (ch = QUOTE) {
                inQuotes := true
            } else if (ch = LBK) {
                depthArr++
            } else if (ch = RBK) {
                depthArr--
                if (depthArr = 0) {
                    break
                }
            }
        }
        arrEnd++
    }
    if (arrEnd > len) {
        return cmds
    }

    inner := SubStr(text, arrStart + 1, arrEnd - arrStart - 1)

    ; 在数组内逐对象扫描
    p := 1
    innerLen := StrLen(inner)
    while (p <= innerLen) {
        objStart := InStr(inner, LB, , p)
        if !objStart {
            break
        }

        ; 找匹配的 '}'
        depth := 0
        q := objStart
        inQ := false
        esc := false
        while (q <= innerLen) {
            ch := SubStr(inner, q, 1)
            if inQ {
                if esc {
                    esc := false
                } else if (ch = BKSLASH) {
                    esc := true
                } else if (ch = QUOTE) {
                    inQ := false
                }
            } else {
                if (ch = QUOTE) {
                    inQ := true
                } else if (ch = LB) {
                    depth++
                } else if (ch = RB) {
                    depth--
                    if (depth = 0) {
                        break
                    }
                }
            }
            q++
        }
        if (q > innerLen) {
            break
        }

        objStr := SubStr(inner, objStart, q - objStart + 1)
        obj := ParseOneObj(objStr)
        if (obj.HasProp("name") && obj.HasProp("cmd") && obj.name != "") {
            cmds.Push(obj)
        }
        p := q + 1
    }
    return cmds
}

ParseOneObj(s) {
    obj := {}
    obj.tags := []
    obj.single := false

    if ((v := GetJsonField(s, "name")) != "") {
        obj.name := v
    }
    if ((v := GetJsonField(s, "cmd")) != "") {
        obj.cmd := v
    }
    if (arr := GetJsonArray(s, "tags")) {
        for t in arr {
            obj.tags.Push(t)
        }
    }
    if ((v := GetJsonField(s, "single")) != "") {
        obj.single := (v = "true")
    }
    ; ========== 新增：解析 hot‑key 字段 ==========
    if ((v := GetJsonField(s, "hotkey")) != "") {
        obj.hotkey := v
    }
    if !obj.HasProp("name") {
        obj.name := ""
    }
    if !obj.HasProp("cmd") {
        obj.cmd := ""
    }
    return obj
}

GetJsonField(s, key) {
    QUOTE := Chr(34)   ; "
    BKSLASH := Chr(92)

    pos := InStr(s, QUOTE . key . QUOTE)
    if !pos {
        return ""
    }
    rest := SubStr(s, pos + StrLen(key) + 2)
    colon := InStr(rest, ":")
    if !colon {
        return ""
    }
    rest := LTrim(SubStr(rest, colon + 1))

    if (SubStr(rest, 1, 1) = QUOTE) {
        ; 字符串
        rest := SubStr(rest, 2)
        out := ""
        escape := false
        loop parse, rest {
            ch := A_LoopField
            if escape {
                if (ch = "n") {
                    out .= "`n"
                } else if (ch = "t") {
                    out .= "`t"
                } else if (ch = "r") {
                    out .= "`r"
                } else {
                    out .= ch
                }
                escape := false
            } else if (ch = BKSLASH) {
                escape := true
            } else if (ch = QUOTE) {
                break
            } else {
                out .= ch
            }
        }
        return out
    }

    ; 数字 / 布尔
    end := 1
    len := StrLen(rest)
    while (end <= len) {
        ch := SubStr(rest, end, 1)
        if (ch = "," || ch = "}" || ch = " " || ch = "`n" || ch = "`r" || ch = "`t") {
            break
        }
        end++
    }
    return Trim(SubStr(rest, 1, end - 1))
}

GetJsonArray(s, key) {
    QUOTE := Chr(34)

    pos := InStr(s, QUOTE . key . QUOTE)
    if !pos {
        return ""
    }
    rest := SubStr(s, pos + StrLen(key) + 2)
    lb := InStr(rest, "[")
    if !lb {
        return ""
    }
    rest := SubStr(rest, lb + 1)
    rb := InStr(rest, "]")
    if !rb {
        return ""
    }
    inner := SubStr(rest, 1, rb - 1)

    arr := []
    p := 1
    len := StrLen(inner)
    while (p <= len) {
        p := InStr(inner, QUOTE, , p)
        if !p {
            break
        }
        endQ := InStr(inner, QUOTE, , p + 1)
        if !endQ {
            break
        }
        arr.Push(SubStr(inner, p + 1, endQ - p - 1))
        p := endQ + 1
    }
    return arr
}

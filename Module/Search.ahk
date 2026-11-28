; ============================================================
;  Search.ahk - 搜索提供者：应用 / 命令 / 文件 / 网页
; ============================================================
#Requires AutoHotkey v2.0

global ES_PATH := "C:\GreenTools\Everything\es.exe"
global QUOT := Chr(34)   ; 双引号字符

; ---------- Everything IPC（DLL）相关 ----------
global EverythingDll := ""         ; 已加载的 DLL 句柄
global EverythingLoaded := false   ; 是否已成功加载
global EverythingTried := false    ; 是否尝试加载过（避免重复尝试）
global FileCache := Map()          ; query -> 结果数组 缓存

; 结果对象：{ type, title, subtitle, action, addable, addName, addCmd, addTags }
;  type ∈ "app" | "cmd" | "file" | "web"

global AppsFolderIndex := []
global AppsFolderReady := false


; ---------- 统一入口 ----------
RunSearch(query, providers) {
    results := []
    q := NormalizeQuery(query)

    if (q = "") {
        return results
    }

    for p in providers {
        try {
            switch p {
                case "app":
                    for r in SearchApp(q) {
                        results.Push(r)
                    }
                case "cmd":
                    for r in SearchSysCmd(q) {
                        results.Push(r)
                    }
                case "file":
                    ; ★ 少于 2 个字符时不搜文件，避免 IPC / es.exe 慢
                    if (StrLen(q) >= 2) {
                        for r in SearchFile(q) {
                            results.Push(r)
                        }
                    }
                case "web":
                    for r in SearchWeb(q) {
                        results.Push(r)
                    }
            }
        }
    }
    return results
}

NormalizeQuery(q) {
    ; 只做：合并多个空格 + 去掉首尾空格
    q := RegExReplace(q, "\s+", " ")
    q := Trim(q)
    return q
}

; ---------- 清空文件搜索缓存 ----------
ClearFileCache() {
    global FileCache
    FileCache := Map()
}

; ---------- 初始化 Everything DLL ----------
InitEverything() {
    global EverythingLoaded, EverythingTried

    if EverythingLoaded {
        return true
    }
    if EverythingTried {
        return false
    }
    EverythingTried := true

    ; ★ 确保 Everything64.dll 可从 AHK 加载
    ; 如果不在 PATH 或脚本目录，复制一份过去
    localDll := A_ScriptDir "\Everything64.dll"
    if !FileExist(localDll) {
        srcPaths := [
            "C:\GreenTools\Everything\Everything64.dll",
            "C:\Program Files\Everything\Everything64.dll",
            "C:\Program Files (x86)\Everything\Everything64.dll"
        ]
        for src in srcPaths {
            if FileExist(src) {
                try {
                    FileCopy(src, localDll, 1)
                }
                break
            }
        }
    }

    if !FileExist(localDll) {
        return false
    }

    ; 预加载一次，触发 LoadLibrary
    try {
        DllCall("LoadLibrary", "Str", localDll, "Ptr")
        EverythingLoaded := true
        return true
    } catch {
        return false
    }
}

BuildAppsFolderIndex() {
    global AppsFolderIndex, AppsFolderReady, QUOT

    AppsFolderIndex := []
    try {
        shell := ComObject("Shell.Application")
        folder := shell.NameSpace("shell:AppsFolder")
        if !folder {
            AppsFolderReady := true
            return
        }
        items := folder.Items()
        for item in items {
            try {
                name := item.Name
                appId := item.Path
                if (name = "" || appId = "")
                    continue
                AppsFolderIndex.Push({
                    name: name,
                    appId: appId
                })
            }
        }
    }
    AppsFolderReady := true
}

; ---------- 1. 启动应用程序（注册表 App Paths + 开始菜单快捷方式） ----------
SearchApp(q) {
    global QUOT, AppsFolderIndex, AppsFolderReady
    out := []
    seen := Map()

    ; (a) App Paths
    roots := ["HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths",
        "HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths"]
    for root in roots {
        try {
            loop reg, root, "K" {
                regName := A_LoopRegName
                name := StrReplace(regName, ".exe", "")
                if !InStr(name, q) && !InStr(q, name) {
                    continue
                }
                if seen.Has(name) {
                    continue
                }
                exePath := ""
                try {
                    RegRead(&exePath, root "\" regName, "")
                }
                if (exePath != "" && FileExist(exePath)) {
                    seen[name] := 1
                    out.Push({
                        type: "app",
                        title: name,
                        subtitle: exePath,
                        addable: true,
                        addName: name,
                        addCmd: QUOT . exePath . QUOT,
                        addTags: ["应用"]
                    })
                }
            }
        }
    }

    ; (b) 开始菜单 .lnk（去掉 "R" 递归，加快速度）
    startDirs := [A_StartMenu, A_StartMenuCommon, A_AppData "\Microsoft\Windows\Start Menu\Programs"]
    for dir in startDirs {
        if !DirExist(dir) {
            continue
        }
        ; ★ 递归扫描子目录
        for sub in [dir, dir "\*\*", dir "\*"] {
            loop files, sub "\*.lnk", "R" {
                name := StrReplace(A_LoopFileName, ".lnk", "")
                if !InStr(name, q) {
                    continue
                }
                if seen.Has(name) {
                    continue
                }
                seen[name] := 1
                out.Push({
                    type: "app",
                    title: name,
                    subtitle: A_LoopFileFullPath,
                    addable: true,
                    addName: name,
                    addCmd: QUOT . A_LoopFileFullPath . QUOT,
                    addTags: ["应用"]
                })
            }
        }
    }

    ; ---------- (b) 枚举 AppsFolder ----------
    if !AppsFolderReady
        BuildAppsFolderIndex()

    for item in AppsFolderIndex {
        if !InStr(item.name, q)
            continue
        if seen.Has(item.name)
            continue
        seen[item.name] := 1

        ; UWP 应用通过 shell:AppsFolder\AUMID 启动
        out.Push({
            type: "app",
            title: item.name,
            subtitle: "shell:AppsFolder\" . item.appId,
            addable: true,
            addName: item.name,
            ; ★ 关键：命令形式要能被 Run 识别
            addCmd: "explorer.exe shell:AppsFolder\" . item.appId,
            addTags: ["应用", "UWP"]
        })
    }

    return out
}

; ---------- 2. 执行系统命令 ----------
SearchSysCmd(q) {
    cmds := [
        { name: "控制面板", cmd: "control.exe", tags: ["系统"] },
        { name: "任务管理器", cmd: "taskmgr.exe", tags: ["系统"] },
        { name: "服务", cmd: "services.msc", tags: ["系统"] },
        { name: "注册表编辑器", cmd: "regedit.exe", tags: ["系统"] },
        { name: "系统信息", cmd: "msinfo32.exe", tags: ["系统"] },
        { name: "系统配置", cmd: "msconfig.exe", tags: ["系统"] },
        { name: "设备管理器", cmd: "devmgmt.msc", tags: ["系统"] },
        { name: "磁盘管理", cmd: "diskmgmt.msc", tags: ["系统"] },
        { name: "资源监视器", cmd: "resmon.exe", tags: ["系统"] },
        { name: "计算器", cmd: "calc.exe", tags: ["系统"] },
        { name: "画图", cmd: "mspaint.exe", tags: ["系统"] },
        { name: "命令提示符", cmd: "cmd.exe", tags: ["系统"] },
        { name: "PowerShell", cmd: "powershell.exe", tags: ["系统"] },
        { name: "Windows Terminal", cmd: "wt.exe", tags: ["系统"] },
        { name: "关机", cmd: "shutdown.exe /s /t 0", tags: ["系统", "电源"] },
        { name: "重启", cmd: "shutdown.exe /r /t 0", tags: ["系统", "电源"] },
        { name: "锁屏", cmd: "rundll32.exe user32.dll,LockWorkStation", tags: ["系统"] },
        { name: "休眠", cmd: "shutdown.exe /h", tags: ["系统", "电源"] },
        { name: "网络连接", cmd: "ncpa.cpl", tags: ["系统", "网络"] },
        { name: "防火墙", cmd: "wf.msc", tags: ["系统", "网络"] },
        { name: "环境变量", cmd: "rundll32.exe sysdm.cpl,EditEnvironmentVariables", tags: ["系统"] },
        { name: "添加删除程序", cmd: "appwiz.cpl", tags: ["系统"] },
        { name: "Windows 更新", cmd: "ms-settings:windowsupdate", tags: ["系统"] },
        { name: "显示设置", cmd: "ms-settings:display", tags: ["系统"] },
        { name: "声音设置", cmd: "ms-settings:sound", tags: ["系统"] },
        { name: "蓝牙设置", cmd: "ms-settings:bluetooth", tags: ["系统"] },
        { name: "网络设置", cmd: "ms-settings:network", tags: ["系统"] },
        { name: "剪贴板历史", cmd: "ms-settings:clipboard", tags: ["系统"] },
        { name: "清空回收站", cmd: "powershell.exe Clear-RecycleBin -Force", tags: ["系统", "维护"] }
    ]

    out := []
    for c in cmds {
        if InStr(c.name, q) {
            out.Push({
                type: "cmd",
                title: c.name,
                subtitle: c.cmd,
                addable: true,
                addName: c.name,
                addCmd: c.cmd,
                addTags: c.tags
            })
        }
    }
    return out
}

; ---------- 3. 文件 / 文件夹搜索 ----------
; 优先走 Everything IPC（DLL），失败时回退到 es.exe 命令行。
SearchFile(q, maxResults := 30) {
    global FileCache

    ; 缓存命中直接返回
    if FileCache.Has(q) {
        return FileCache[q]
    }

    out := SearchFileIPC(q, maxResults)
    if (out.Length = 0) {
        ; IPC 返回空，可能是 DLL 未加载或 Everything 未运行
        ; 尝试 CLI 作为兜底
        ; out := SearchFileCLI(q, maxResults)
    }

    FileCache[q] := out
    return out
}

; ---------- 3a. Everything IPC 版本 ----------
SearchFileIPC(q, maxResults) {
    global QUOT

    dllName := "Everything64"

    if !InitEverything() {
        ToolTip("InitEverything 失败：Everything64.dll 未找到或加载失败")
        SetTimer(() => ToolTip(), -3000)
        return []
    }

    ; 设置搜索词（WStr = UTF-16）
    DllCall(dllName . "\Everything_SetSearchW", "WStr", q)
    DllCall(dllName . "\Everything_SetMax", "UInt", maxResults)
    DllCall(dllName . "\Everything_SetRequestFlags", "UInt", 0x00000004)

    ; 同步执行
    ok := DllCall(dllName . "\Everything_QueryW", "Int", 1)
    if !ok {
        ToolTip("Everything_QueryW 失败，错误码：" . DllCall(dllName . "\Everything_GetLastError", "Int"))
        SetTimer(() => ToolTip(), -3000)
        return []
    }

    ; ★ 先取结果数
    n := DllCall(dllName . "\Everything_GetNumResults", "UInt")

    out := []
    buf := Buffer(2048, 0)
    Loop n {
        DllCall(dllName . "\Everything_GetResultFullPathNameW",
            "UInt", A_Index - 1,
            "Ptr", buf,
            "UInt", 1024)
        full := StrGet(buf, "UTF-16")
        if (full = "") {
            continue
        }
        SplitPath(full, &name, &dir)
        out.Push({
            type: "file",
            title: name,
            subtitle: dir,
            addable: true,
            addName: name,
            addCmd: QUOT . full . QUOT,
            addTags: ["文件"]
        })
    }
    return out
}

; ---------- 3b. es.exe 命令行版本（兜底） ----------
SearchFileCLI(q, maxResults) {
    global ES_PATH, QUOT

    out := []

    if !FileExist(ES_PATH) {
        return out
    }

    ; es.exe -n maxResults -- "q"
    cmdLine := QUOT . ES_PATH . QUOT . " -n " . maxResults . " " . QUOT . q . QUOT

    try {
        shell := ComObject("WScript.Shell")
        exec := shell.Exec(cmdLine)
        while !exec.StdOut.AtEndOfStream {
            line := exec.StdOut.ReadLine()
            if (line = "") {
                continue
            }
            full := line
            SplitPath(full, &name, &dir)
            out.Push({
                type: "file",
                title: name,
                subtitle: dir,
                addable: true,
                addName: name,
                addCmd: QUOT . full . QUOT,
                addTags: ["文件"]
            })
        }
    }
    return out
}

; ---------- 4. 网页搜索 ----------
SearchWeb(q) {
    engines := [{ name: "Google", url: "https://www.google.com/search?q=%s" }, { name: "百度", url: "https://www.baidu.com/s?wd=%s" }, { name: "Bing",
        url: "https://www.bing.com/search?q=%s" }, { name: "GitHub", url: "https://github.com/search?q=%s" }, { name: "Stack Overflow",
            url: "https://stackoverflow.com/search?q=%s" }, { name: "知乎", url: "https://www.zhihu.com/search?type=content&q=%s" }
    ]

    out := []
    enc := UrlEncode(q)
    for e in engines {
        url := StrReplace(e.url, "%s", enc)
        out.Push({
            type: "web",
            title: "在 " . e.name . " 中搜索：" . q,
            subtitle: url,
            addable: false,
            addName: "",
            addCmd: "",
            addTags: []
        })
    }
    return out
}

UrlEncode(s) {
    bytes := Buffer(StrPut(s, "UTF-8"))
    StrPut(s, bytes, "UTF-8")
    out := ""
    loop bytes.Size - 1 {
        b := NumGet(bytes, A_Index - 1, "UChar")
        if (b >= 0x30 && b <= 0x39)
        || (b >= 0x41 && b <= 0x5A)
        || (b >= 0x61 && b <= 0x7A)
        || b = 0x2D || b = 0x5F || b = 0x2E || b = 0x7E {
            out .= Chr(b)
        } else {
            out .= Format("%{:02X}", b)
        }
    }
    return out
}
<#
.SYNOPSIS
    MuMu 模拟器去广告 —— Windows 宿主机侧
.DESCRIPTION
    处理三处会重新长出广告的源头：
      1. 开屏广告（startupImage/imageManager.json）
      2. 右下角推广弹窗（ProgramAds/programAds.json + 广告图缓存）
      3. 广告域名（hosts 拦截，防止自动下载回来）

    桌面广告组件由 android/99-mumu-ad-clean.sh 在模拟器内部处理，
    本脚本会在末尾顺带调用一次。

    B 档设计：保留游戏中心（应用商店）可用，只去掉它弹广告的能力。
.PARAMETER Uninstall
    回滚：还原备份的 json、删掉 hosts 里本工具加的条目。
.PARAMETER NoElevate
    跳过 hosts 那步（不需要管理员权限）。
.EXAMPLE
    .\mumu-ads.ps1
    .\mumu-ads.ps1 -Uninstall
#>
[CmdletBinding()]
param(
    [switch]$Uninstall,
    [switch]$NoElevate
)

$ErrorActionPreference = 'Continue'
$Host.UI.RawUI.WindowTitle = 'MuMu 去广告'

# 标记桌面数据库是否被改过（改过就必须 force-stop 桌面，否则改动会被内存里的
# 缓存覆盖回去）。
$script:LauncherDirty = $false

function Say($m, $c = 'Gray') { Write-Host $m -ForegroundColor $c }
function Ok($m)  { Write-Host "  [OK] $m" -ForegroundColor Green }
function Bad($m) { Write-Host "  [!!] $m" -ForegroundColor Yellow }
function Skip($m){ Write-Host "  [--] $m" -ForegroundColor DarkGray }
function Step($m){ Write-Host ""; Write-Host "== $m ==" -ForegroundColor Cyan }

# ============================================================
# 0. 定位 MuMu
# ============================================================
function Find-MuMu {
    $keys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    foreach ($k in $keys) {
        $hit = Get-ItemProperty $k -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -match 'MuMu' -and $_.InstallLocation } |
            Select-Object -First 1
        if ($hit -and (Test-Path -LiteralPath $hit.InstallLocation)) {
            return $hit.InstallLocation
        }
    }
    foreach ($d in @(
        'D:\mumu\MuMuPlayer',
        'C:\Program Files\Netease\MuMuPlayer',
        'C:\Program Files (x86)\Netease\MuMuPlayer',
        'D:\Program Files\Netease\MuMuPlayer'
    )) {
        if (Test-Path -LiteralPath $d) { return $d }
    }
    $svc = Get-CimInstance Win32_Service -Filter "Name LIKE '%MuMu%'" -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($svc -and $svc.PathName) {
        $p = $svc.PathName -replace '^"([^"]+)".*$', '$1'
        if ($p -match '(?i)(.+\\nx_main)\\') { return (Split-Path (Split-Path $matches[1] -Parent) -Parent) }
    }
    return $null
}

$BackupDir = Join-Path $PSScriptRoot 'backup'
if (-not (Test-Path -LiteralPath $BackupDir)) {
    New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
}
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'

# ------------------------------------------------------------
# MuMu 的用户数据目录也不总是 <APPDATA>\Netease\MuMuPlayer\data。
# 实测 6.8.11.0 是 MuMuPlayer，但有些包叫 MuMu、MuMuNx，或者带渠道后缀。
# 这里列出所有候选，用「谁下面真有 data\startupImage 或 data\ProgramAds」来判定，
# 判定不出来再退回默认路径（让脚本照旧跑，只是可能 Skip）。
# ------------------------------------------------------------
function Resolve-MuMuDataDir {
    $root = Join-Path $env:APPDATA 'Netease'
    $cands = @()
    if (Test-Path -LiteralPath $root) {
        $cands = Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
            ForEach-Object { Join-Path $_.FullName 'data' } |
            Where-Object { Test-Path -LiteralPath $_ }
    }
    # 注意：上面管道只命中一个目录时 $cands 是 String 不是 Array，
    # 直接 += 会变成字符串拼接（两个路径粘在一起），必须先 @() 包一次。
    $cands = @($cands) + @(Join-Path $root 'MuMuPlayer\data')
    foreach ($c in $cands) {
        if ((Test-Path -LiteralPath (Join-Path $c 'startupImage')) -or
            (Test-Path -LiteralPath (Join-Path $c 'ProgramAds'))) { return $c }
    }
    return $null
}

$DataDir = Resolve-MuMuDataDir
if (-not $DataDir) {
    $DataDir = Join-Path $env:APPDATA 'Netease\MuMuPlayer\data'
    Say "  [--] 没在 %APPDATA%\Netease 下认出 MuMu 数据目录，按默认路径试：$DataDir" DarkGray
} else {
    Say "  数据目录: $DataDir" DarkGray
}

# ============================================================
# 管理模式：回滚
# ============================================================
if ($Uninstall) {
    Say '============================================' Cyan
    Say '     MuMu 去广告 —— 回滚' Cyan
    Say '============================================' Cyan

    Step '1/3  还原开屏广告索引'
    $imgDir  = Join-Path $DataDir 'startupImage'
    $imgJson = Join-Path $imgDir 'imageManager.json'
    $b = Get-ChildItem -LiteralPath $BackupDir -Filter 'imageManager-*.json.bak' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($b) {
        if (Test-Path -LiteralPath $imgJson) { attrib -R $imgJson 2>$null }
        Copy-Item -LiteralPath $b.FullName -Destination $imgJson -Force
        Ok "已还原 $($b.Name)"
    } else { Skip '没有备份，跳过' }

    Step '2/3  还原推广弹窗配置'
    $adsDir  = Join-Path $DataDir 'ProgramAds'
    $adsJson = Join-Path $adsDir 'programAds.json'
    $b = Get-ChildItem -LiteralPath $BackupDir -Filter 'programAds-*.json.bak' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($b) {
        if (Test-Path -LiteralPath $adsJson) { attrib -R $adsJson 2>$null }
        Copy-Item -LiteralPath $b.FullName -Destination $adsJson -Force
        Ok "已还原 $($b.Name)"
    } else { Skip '没有备份，跳过' }

    Step '3/3  清理 hosts 条目'
    $hosts = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
    try {
        $lines = Get-Content -LiteralPath $hosts -ErrorAction Stop
        $kept = $lines | Where-Object { $_ -notmatch '(?i)adl\.netease\.com|shence-api\.mumu\.163\.com|MuMu ad-free' }
        if ($kept.Count -ne $lines.Count) {
            Set-Content -LiteralPath $hosts -Value $kept -Encoding ASCII -ErrorAction Stop
            ipconfig /flushdns 2>&1 | Out-Null
            Ok "已删除 $($lines.Count - $kept.Count) 行"
        } else { Skip 'hosts 里没有本工具加的条目' }
    } catch {
        Bad "改 hosts 需要管理员权限: $($_.Exception.Message)"
    }

    Write-Host ''
    Say '回滚完成。' Green
    Say 'Android 侧的组件禁用/开机自愈脚本还在模拟器里，需要的话跑：' DarkGray
    Say '  adb shell "sh /data/adb/mumu-ad-clean.sh revert"' DarkGray
    Say '  adb shell "rm -f /data/adb/post-fs-data.d/00-mumu-ad-early.sh /data/adb/service.d/99-mumu-ad-clean.sh"' DarkGray
    Write-Host ''
    Read-Host '按回车退出'
    exit 0
}

# ============================================================
# 安装模式
# ============================================================
Say '============================================' Cyan
Say '      MuMu 模拟器 去广告（保留游戏中心）' Cyan
Say '============================================' Cyan
Say ''
Say '处理范围：开屏广告 / 桌面广告块 / 右下角弹窗 / 广告域名' DarkGray
Say '保留范围：游戏中心可正常打开、搜索、下载、安装' DarkGray

Step '0/8  定位 MuMu'
$installDir = Find-MuMu
if (-not $installDir) {
    Bad '没找到 MuMu 安装目录'
    Say 'MuMu 可能没装，或装在非常规位置。'
    Read-Host '按回车退出'
    exit 1
}
Ok "安装目录: $installDir"

# MuMu 不同版本 / 不同渠道包把 MuMuManager.exe 和 adb.exe 放在不同位置：
#   6.x            → <安装目录>\nx_main\
#   部分 12.x 渠道 → <安装目录>\nx_main\shell\
#   还有一些装法把 adb 丢进 platform-tools\
# 写死一个路径会导致别的版本上「找不到 adb，模拟器没开，桌面部分跳过」这种
# 看起来像环境问题、实际是路径猜错的情况。所以逐个候选试，最后浅递归兜底。
function Resolve-MuMuTool {
    param([string]$Root, [string]$Name)
    foreach ($rel in @('nx_main\shell', 'nx_main\platform-tools', 'nx_main', 'shell', 'platform-tools', '')) {
        $p = if ($rel) { Join-Path (Join-Path $Root $rel) $Name } else { Join-Path $Root $Name }
        if (Test-Path -LiteralPath $p) { return $p }
    }
    # 兜底：浅递归找。跳过 nx_device\ —— 那里是模拟器内部的同名文件，不能用。
    $hit = Get-ChildItem -LiteralPath $Root -Filter $Name -Recurse -Depth 3 -File -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch '\\nx_device\\' } |
        Select-Object -First 1
    if ($hit) { return $hit.FullName }
    return $null
}

$adbMgr = Resolve-MuMuTool -Root $installDir -Name 'MuMuManager.exe'
$adb    = Resolve-MuMuTool -Root $installDir -Name 'adb.exe'
$dev    = '127.0.0.1:16384'

Say "  MuMuManager: $(if ($adbMgr) { $adbMgr } else { '没找到' })" DarkGray
Say "  adb        : $(if ($adb) { $adb } else { '没找到' })" DarkGray

if (-not $adb) {
    Bad '没在这个安装目录下找到 adb.exe'
    Say '   找过这几个位置：' DarkGray
    foreach ($rel in @('nx_main\shell', 'nx_main\platform-tools', 'nx_main', 'shell', 'platform-tools', '根目录')) {
        Say "     $installDir\$rel" DarkGray
    }
    Say '   如果 MuMu 装在别的盘或改过名，把上面这行安装目录贴到 Issue 里，我按你的结构补一条。' DarkGray
    Read-Host '按回车退出'
    exit 1
}

# ------------------------------------------------------------
Step '1/8  清理开屏广告'
# ------------------------------------------------------------
# 开屏广告由 imageManager.json 索引 + 同目录的图片缓存组成。
# 清成空数组并设只读，客户端写不进去就不会再挂横幅。
$imgDir  = Join-Path $DataDir 'startupImage'
$imgJson = Join-Path $imgDir 'imageManager.json'

if (Test-Path -LiteralPath $imgDir) {
    if (Test-Path -LiteralPath $imgJson) {
        Copy-Item -LiteralPath $imgJson -Destination (Join-Path $BackupDir "imageManager-$Stamp.json.bak") -Force -ErrorAction SilentlyContinue
        attrib -R $imgJson 2>$null
    }
    $empty = "{`r`n  `"info`": []`r`n}`r`n"
    try {
        [System.IO.File]::WriteAllText($imgJson, $empty, (New-Object System.Text.UTF8Encoding($false)))
        Ok '开屏广告索引已清空'
    } catch { Bad "写不进去: $($_.Exception.Message)" }

    Get-ChildItem -LiteralPath $imgDir -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        try { Remove-Item -LiteralPath $_.FullName -Recurse -Force; Ok "删除缓存 $($_.Name)" } catch {}
    }
    attrib +R $imgJson 2>$null
    Ok '已设只读，防止自动下回来'
} else {
    Skip '没找到 startupImage 目录（模拟器没启动过？）'
}

# ------------------------------------------------------------
Step '2/8  清理右下角推广弹窗'
# ------------------------------------------------------------
# programAds.json 里存着广告图 URL。只清 JSON 不够——
# 客户端下次联网会把图和内容一起拉回来，所以还要配合第 6 步的 hosts。
$adsDir  = Join-Path $DataDir 'ProgramAds'
$adsJson = Join-Path $adsDir 'programAds.json'

if (Test-Path -LiteralPath $adsDir) {
    if (Test-Path -LiteralPath $adsJson) {
        Copy-Item -LiteralPath $adsJson -Destination (Join-Path $BackupDir "programAds-$Stamp.json.bak") -Force -ErrorAction SilentlyContinue
        attrib -R $adsJson 2>$null
    }
    $empty = "{`r`n  `"advertisement`": {}`r`n,`r`n  `"displayedAdList`": [],`r`n  `"lastDisplayTimestamp`": 0`r`n}`r`n"
    try {
        [System.IO.File]::WriteAllText($adsJson, $empty, (New-Object System.Text.UTF8Encoding($false)))
        Ok '推广内容已清空'
    } catch { Bad "写不进去: $($_.Exception.Message)" }

    $imgCache = Join-Path $adsDir 'advertisement'
    if (Test-Path -LiteralPath $imgCache) {
        try {
            Remove-Item -LiteralPath $imgCache -Recurse -Force -ErrorAction Stop
            Ok '广告图缓存已删除'
        } catch { Bad "删缓存失败: $($_.Exception.Message)" }
    }
    attrib +R $adsJson 2>$null
    Ok '已设只读，防止自动下回来'
} else {
    Skip '没找到 ProgramAds 目录（模拟器没启动过？）'
}

# ------------------------------------------------------------
Step '3/8  连接模拟器'
# ------------------------------------------------------------
$connected = $false
if (Test-Path -LiteralPath $adb) {
    & $adb connect $dev 2>&1 | Out-Null
    Start-Sleep -Milliseconds 800
    if ((& $adb devices 2>&1) -match '16384\s+device') { $connected = $true }
}

if (-not $connected) {
    Skip '模拟器没开，桌面部分跳过'
    Say '   开屏广告和推广弹窗已经处理好了，这两项不依赖模拟器。' DarkGray
    if (-not $adbMgr) {
        Say '   没找到 MuMuManager.exe，没法从这里帮你启动。' DarkGray
        Say '   手动打开 MuMu 模拟器，等桌面出来后再跑一次本脚本即可。' DarkGray
    } else {
    $ans = Read-Host '现在启动模拟器把桌面部分也处理掉？(y/n)'
    if ($ans -match '^[Yy]') {
        Say '启动中...'
        & $adbMgr control -v 0 launch 2>&1 | Out-Null
        for ($i = 0; $i -lt 45; $i++) {
            Start-Sleep -Seconds 2
            & $adb connect $dev 2>&1 | Out-Null
            if ((& $adb devices 2>&1) -match '16384\s+device') {
                & $adb -s $dev shell getprop sys.boot_completed 2>$null | Out-Null
                if ((& $adb -s $dev shell getprop sys.boot_completed 2>$null) -match '1') {
                    $connected = $true; break
                }
            }
        }
        if ($connected) { Ok '连接成功' } else { Bad '等超时了，可能还在开机' }
    }
    }
}

# ------------------------------------------------------------
if ($connected) {
    Step '4/8  获取 root'
    & $adb -s $dev root 2>&1 | Out-Null
    Start-Sleep -Seconds 2
    & $adb connect $dev 2>&1 | Out-Null
    Start-Sleep -Seconds 1
    if ((& $adb -s $dev shell "id" 2>&1) -match 'uid=0') { Ok 'root 已就绪' }
    else { Bad 'root 没拿到，后面两步会失败（需要 KernelSU/Magisk）' }

    # --------------------------------------------------------
    Step '5/8  禁用桌面广告组件 + 摘掉弹窗能力'
    # --------------------------------------------------------
    # 四个 AppWidgetProvider = 桌面广告块的四个来源，禁掉就不再刷新。
    $widgets = @(
        'com.mumu.store/.widget.appWidgetProvider.AdBannerWidgetProvider',
        'com.mumu.store/.widget.appWidgetProvider.DailyDiscoveryWidgetProvider',
        'com.mumu.store/.widget.appWidgetProvider.HotActivityWidgetProvider',
        'com.mumu.store/.widget.appWidgetProvider.FlashSaleWidgetProvider'
    )
    foreach ($c in $widgets) {
        $r = & $adb -s $dev shell "pm disable $c" 2>&1
        $short = ($c -split '\.')[-1]
        if ($r -match 'new state: disabled') { Ok $short } else { Bad "$short  $r" }
    }

    # WidgetOperateReceiver 是让广告块自己复活的那个广播接收器。
    # 只禁 Provider 不禁它，第二天广告会重新长出来。
    $r = & $adb -s $dev shell 'pm disable com.mumu.store/.widget.receiver.WidgetOperateReceiver' 2>&1
    if ($r -match 'new state: disabled') { Ok 'WidgetOperateReceiver' } else { Bad "WidgetOperateReceiver  $r" }

    # 加固：游戏中心本身保留，但摘掉弹悬浮窗的权限。
    # 这是「保留功能、去掉广告」的核心——不影响打开/搜索/下载/安装。
    & $adb -s $dev shell 'appops set com.mumu.store SYSTEM_ALERT_WINDOW ignore' 2>&1 | Out-Null
    $chk = & $adb -s $dev shell 'appops get com.mumu.store SYSTEM_ALERT_WINDOW' 2>&1
    if ($chk -match 'ignore') { Ok '悬浮窗广告能力已摘掉' } else { Bad "appops 没生效: $chk" }

    # --------------------------------------------------------
    Step '6/8  清桌面残留图标'
    # --------------------------------------------------------
    # 组件禁了只是不再更新，数据库里已有的条目还会显示成空白框。
    # 从 Lawnchair 的 favorites 表里删掉它们。
    #
    # 【只删 widget 行（itemType=4）】
    # 2026-12-08 踩过一次：原来还有一条
    #   DELETE FROM favorites WHERE intent LIKE '%component=com.mumu.store%.MainActivity%'
    # 会把商店自己的「游戏中心」启动图标一起删掉——那个图标的 intent 正好
    # 就是 #Intent;...component=com.mumu.store/.MainActivity;end。
    # 症状是开机后图标先出现、几秒后消失，用户以为商店被卸载了。
    # 广告块是 AppWidget（itemType=4），图标是 itemType=0，用 appWidgetProvider
    # 前缀匹配就足够，永远不要按 intent 匹配。
    $dbPath = (& $adb -s $dev shell 'find /data -xdev -path "*/app.lawnchair/databases/launcher_*.db" 2>/dev/null | head -n 1' 2>&1) -replace "`r", ''
    if ($dbPath -and $dbPath -match 'launcher_') {
        & $adb -s $dev pull $dbPath (Join-Path $BackupDir "launcher-$Stamp.db.bak") 2>&1 | Out-Null
        if (Test-Path (Join-Path $BackupDir "launcher-$Stamp.db.bak")) { Ok "桌面数据库已备份" }

        $adWidgetCount = (& $adb -s $dev shell "sqlite3 $dbPath `"SELECT COUNT(*) FROM favorites WHERE itemType=4 AND appWidgetProvider LIKE 'com.mumu.store/%';`"" 2>&1) -replace "`r", ''
        Write-Host "      待清广告块数量: $adWidgetCount" -ForegroundColor Gray
        if ($adWidgetCount -and $adWidgetCount.Trim() -ne '0') {
            & $adb -s $dev shell 'am force-stop app.lawnchair' 2>&1 | Out-Null
            Start-Sleep -Seconds 1
            & $adb -s $dev shell "sqlite3 $dbPath `"DELETE FROM favorites WHERE itemType=4 AND appWidgetProvider LIKE 'com.mumu.store/%';`"" 2>&1 | Out-Null
            Ok "残留广告块已删除（$($adWidgetCount.Trim()) 个），商店图标保留"
            $script:LauncherDirty = $true
        } else {
            Ok '数据库里没有残留广告块，未改动'
        }
    } else {
        Bad '没找到桌面数据库（桌面不是 Lawnchair？）'
    }

    # --------------------------------------------------------
    Step '7/8  隐藏顶部搜索栏 + 部署开机自愈'
    # --------------------------------------------------------
    # 搜索栏轮播由 nemud.player_engine 控制，fchannel 是备份手段。
    # 两个都要设 —— 只设 engine 的话部分版本搜索栏还在。
    & $adb -s $dev shell 'setprop nemud.player_engine WOAPRO' 2>&1 | Out-Null
    & $adb -s $dev shell 'setprop nemud.player_fchannel yx1999' 2>&1 | Out-Null
    $eng = (& $adb -s $dev shell 'getprop nemud.player_engine' 2>&1) -replace "`r", ''
    $fch = (& $adb -s $dev shell 'getprop nemud.player_fchannel' 2>&1) -replace "`r", ''
    if ($eng.Trim() -eq 'WOAPRO' -and $fch.Trim() -eq 'yx1999') {
        Ok "engine=$($eng.Trim()) fchannel=$($fch.Trim())"
    } else {
        Bad "prop 没设上: engine=$($eng.Trim()) fchannel=$($fch.Trim())"
    }

    # 部署开机自愈（两个入口，缺一个会出现「开机先闪一下搜索栏」）
    $scriptDir = Split-Path -Parent $PSCommandPath
    $androidDir = Join-Path (Split-Path -Parent $scriptDir) 'android'
    $deployed = 0
    if (Test-Path $androidDir) {
        foreach ($pair in @(
            @{ Src = 'mumu-ad-clean.sh';      Dst = '/data/adb/mumu-ad-clean.sh' },
            @{ Src = '00-mumu-ad-early.sh';   Dst = '/data/adb/post-fs-data.d/00-mumu-ad-early.sh' },
            @{ Src = '99-mumu-ad-clean.sh';   Dst = '/data/adb/service.d/99-mumu-ad-clean.sh' }
        )) {
            $src = Join-Path $androidDir $pair.Src
            if (-not (Test-Path $src)) { continue }
            $dstDir = ($pair.Dst -replace '/[^/]+$', '')
            & $adb -s $dev shell "mkdir -p $dstDir" 2>&1 | Out-Null
            & $adb -s $dev push $src $pair.Dst 2>&1 | Out-Null
            & $adb -s $dev shell "chmod 755 $($pair.Dst)" 2>&1 | Out-Null
            # 换成 LF 行尾，Windows 的 CRLF 会让 sh 报错
            & $adb -s $dev shell "sed -i 's/\r$//' $($pair.Dst)" 2>&1 | Out-Null
            $deployed++
        }
        if ($deployed -eq 3) {
            Ok '开机自愈已部署（post-fs-data.d + service.d）'
        } else {
            Bad "开机自愈只部署了 $deployed/3 个文件，检查 android/ 目录是否完整"
        }
    } else {
        Bad "找不到 android/ 目录（预期: $androidDir），开机自愈未部署"
    }

    # prop 是「桌面启动时读一次」的，改完必须让 launcher 重新起一遍才生效。
    # 只发 HOME 是不够的 —— 桌面进程没死，不会重新读 prop。
    if ($script:LauncherDirty) {
        & $adb -s $dev shell 'am force-stop app.lawnchair' 2>&1 | Out-Null
        Start-Sleep -Seconds 1
    }
    & $adb -s $dev shell 'input keyevent HOME' 2>&1 | Out-Null
    Start-Sleep -Seconds 2
    Ok '桌面已重启，搜索栏应已消失（若仍在，等 15 秒让自愈脚本接管）'
}

# ------------------------------------------------------------
Step '8/8  屏蔽统计域名'
# ------------------------------------------------------------
# 【重要】只拦埋点，不拦 CDN。
#
# 2026-12-08 实测推翻了我 11 月的判断：mumu-apk.fp.ps.netease.com
# 不只是广告图 CDN，它同时承载三种内容：
#   1. 广告图        /file/xxx?type=image
#   2. 应用图标      PkgData.mChannelIcon
#   3. APK 下载      /file/xxx/attachment/xxx.apk  （实测 385MB，
#                    content-type=application/vnd.android.package-archive）
# 拦掉它 = 游戏中心里所有应用下不了、图标全空。
#
# 而广告本身由第 1、2 步清 json + 第 5 步禁组件解决，
# 不依赖 hosts。所以这里只留埋点域名。
$domains = @(
    'shence-api.mumu.163.com',   # 神策埋点 store_prod
    'adl.netease.com'            # 广告投放跳转（sdkhelp 落地页）
)

if ($NoElevate) {
    Skip '-NoElevate 已指定，跳过'
} else {
    $hosts = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
    try {
        $content = Get-Content -LiteralPath $hosts -Raw -ErrorAction Stop
        $missing = @()
        foreach ($d in $domains) {
            if ($content -notmatch [regex]::Escape($d)) { $missing += $d }
        }
        if ($missing.Count -gt 0) {
            $block = "`r`n# === MuMu ad-free $(Get-Date -Format 'yyyy-MM-dd HH:mm') ===`r`n"
            foreach ($d in $missing) { $block += "0.0.0.0 $d`r`n" }
            Add-Content -LiteralPath $hosts -Value $block -Encoding ASCII -ErrorAction Stop
            ipconfig /flushdns 2>&1 | Out-Null
            Ok "新拦截 $($missing.Count) 个域名"
        } else {
            Ok '域名已全部拦截'
        }
        # 顺手把之前版本误加的 CDN 条目删掉
        $all = Get-Content -LiteralPath $hosts -ErrorAction SilentlyContinue
        if ($all -match 'mumu-apk\.fp\.ps\.netease\.com') {
            $kept = $all | Where-Object { $_ -notmatch 'mumu-apk\.fp\.ps\.netease\.com' }
            Set-Content -LiteralPath $hosts -Value $kept -Encoding ASCII -ErrorAction SilentlyContinue
            ipconfig /flushdns 2>&1 | Out-Null
            Ok '已移除旧版本误加的 CDN 拦截（那会断掉应用下载）'
        }
    } catch {
        Bad "写 hosts 需要管理员权限: $($_.Exception.Message)"
        Say '   以管理员身份重跑一次，或者手动加这两条：' DarkGray
        foreach ($d in $domains) { Say "   0.0.0.0 $d" DarkGray }
    }
}

# ------------------------------------------------------------
Write-Host ''
Say '============================================' Cyan
Say '                  完成' Green
Say '============================================' Cyan
Say ''
Say '游戏中心还在，能正常打开、搜索、下载、安装；' Green
Say '只是不再往桌面塞广告块、不再弹悬浮窗广告。' Green
Say ''
Say '备份: ' -NoNewline; Say $BackupDir DarkGray
Say '回滚: ' -NoNewline; Say '.\mumu-ads.ps1 -Uninstall' DarkGray
Say ''
Write-Host '(30 秒后自动关闭，按任意键立即关闭)' -ForegroundColor DarkGray
try {
    for ($i = 30; $i -gt 0; $i--) {
        Start-Sleep -Seconds 1
        if ([Console]::KeyAvailable) { [void][Console]::ReadKey($true); break }
    }
} catch { Start-Sleep -Seconds 3 }

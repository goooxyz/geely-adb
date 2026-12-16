<#
  吉利车机 ADB 助手 · geely-adb
  面向吉利车机（银河 OS / Flyme Auto 等安卓车机）的 ADB 交互工具
  用法：双击同目录的「吉利车机ADB助手.bat」，或
        pwsh -ExecutionPolicy Bypass -File .\geely-adb.ps1
        pwsh -ExecutionPolicy Bypass -File .\geely-adb.ps1 -Apk D:\xxx.apk   （一条命令直接装）
  安装包：脚本所在目录下的 app\ 文件夹里放 .apk，脚本会自动列出、选序号即装
  adb：只用脚本目录里的（adb\ 或 platform-tools\），不去搜系统其他位置
#>
param(
    [string]$Apk,
    [switch]$Check
)

$ErrorActionPreference = 'Continue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
try { $OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

# ---------------- 脚本目录（adb / app 都按这个目录找，整体搬走也能用） ----------------
$ScriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
if (-not $ScriptDir) { $ScriptDir = (Get-Location).Path }
$AppDir = Join-Path $ScriptDir 'app'
$Version = '1.1.0'
$script:Serial = $null   # 多设备时选定的车机序列号，后续命令自动带 -s

# ---------------- 定位 adb（只认脚本目录，整包拷走即可用） ----------------
$cand = @(
    (Join-Path $ScriptDir 'adb\adb.exe')            # 推荐结构
    (Join-Path $ScriptDir 'platform-tools\adb.exe') # 官方 platform-tools 原样解压
    (Join-Path $ScriptDir 'adb.exe')                # 直接放在脚本目录
)
$ADB = $cand | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $ADB) {
    Write-Host "找不到 adb。本脚本只使用脚本目录里的 adb，不会去搜系统其他位置。" -ForegroundColor Red
    Write-Host "请把 platform-tools 放到脚本目录，结构如下：" -ForegroundColor DarkGray
    Write-Host "  adb\adb.exe" -ForegroundColor DarkGray
    Write-Host "  adb\AdbWinApi.dll" -ForegroundColor DarkGray
    Write-Host "  adb\AdbWinUsbApi.dll" -ForegroundColor DarkGray
    Write-Host "  adb\fastboot.exe（可选）" -ForegroundColor DarkGray
    exit 1
}
$AdbSource = '脚本自带 ' + $ADB.Substring($ScriptDir.Length).TrimStart('\')

function Run-Adb {
    param([string[]]$AdbArgs)
    # 已选定设备时自动带 -s，避免同时连着手机和车机时 adb 报 more than one device
    $noSerial = @('devices','start-server','kill-server','version','connect','disconnect','pair')
    if ($script:Serial -and $AdbArgs.Count -gt 0 -and $noSerial -notcontains $AdbArgs[0]) {
        $AdbArgs = @('-s', $script:Serial) + $AdbArgs
    }
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'SilentlyContinue'
    $out = & $ADB @AdbArgs 2>&1
    $ErrorActionPreference = $old
    # adb 的 stderr 会被转成 ErrorRecord，直接拼进去会带一坨 CategoryInfo，这里只取消息本体
    $text = foreach ($o in $out) {
        if ($o -is [System.Management.Automation.ErrorRecord]) { $o.Exception.Message }
        else { [string]$o }
    }
    return ($text -join "`n").Trim()
}

function Get-AdbDevices {
    $raw  = Run-Adb @('devices','-l')
    $list = @()
    foreach ($line in ($raw -split "\r?\n")) {
        if ($line -match '^([^\s]+)\s+(device|unauthorized|offline|unknown|recovery|sideload|bootloader)') {
            $serial = $Matches[1]; $state = $Matches[2]
            $model  = if ($line -match 'model:(\S+)') { $Matches[1] } else { '' }
            $list += [pscustomobject]@{ Serial = $serial; State = $state; Model = $model }
        }
    }
    return $list
}

function Test-Connected {
    $d = @(Get-AdbDevices | Where-Object { $_.State -eq 'device' })
    if ($script:Serial) { return (@($d | Where-Object { $_.Serial -eq $script:Serial }).Count -gt 0) }
    return ($d.Count -gt 0)
}

function Select-Device {
    # 只有一台可用设备时自动选中；多台时让用户选，选定后所有命令只操作这台
    $d = @(Get-AdbDevices | Where-Object { $_.State -eq 'device' })
    if ($d.Count -eq 0) { $script:Serial = $null; return }
    if ($script:Serial -and @($d | Where-Object { $_.Serial -eq $script:Serial }).Count -gt 0) { return }
    if ($d.Count -eq 1) { $script:Serial = $d[0].Serial; return }
    Write-Host ""
    Write-Host "  检测到 $($d.Count) 台可用设备，选一台要操作的（车机通常是型号带 Geely/Flyme 的那台）：" -ForegroundColor Yellow
    for ($i = 0; $i -lt $d.Count; $i++) {
        Write-Host ("  {0,2}.  {1}   {2}" -f ($i + 1), $d[$i].Serial, $d[$i].Model)
    }
    if ($Check) { $script:Serial = $d[0].Serial; return }
    $ans = Read-Host "  输入序号（回车选第 1 台）"
    $n = 1
    if ($ans -match '^\d+$') { $n = [int]$ans }
    if ($n -lt 1 -or $n -gt $d.Count) { $n = 1 }
    $script:Serial = $d[$n - 1].Serial
    Write-Host "  已选定: $($script:Serial)" -ForegroundColor Green
}

function Show-Status {
    Run-Adb @('start-server') | Out-Null
    $d = Get-AdbDevices
    if (-not $d -or @($d).Count -eq 0) {
        Write-Host "  未检测到设备" -ForegroundColor Yellow
        Write-Host "  排查顺序：" -ForegroundColor DarkGray
        $ec = Get-EngineeringCode; $ecNext = Get-EngineeringCode -At (Get-Date).AddHours(1)
        Write-Host "   1) 车机电话 App 输入工程模式码 $ec 进工程模式（下一小时起用 $ecNext），设置里打开「ADB 模式」" -ForegroundColor DarkGray
        Write-Host "      （码不是固定的，按当前时间算：#* +（月份+5）+ 日期 + 小时，小时按12小时制 18点=6点，月份、日期、小时前面的0忽略不写）" -ForegroundColor DarkGray
        Write-Host "   2) 用公对公线接车机靠副驾的 USB 数据口，换另一个口/换线再试" -ForegroundColor DarkGray
        Write-Host "   3) 如果车机屏幕弹出「允许 USB 调试」时务必点允许（如果没弹就忽略这一步）" -ForegroundColor DarkGray
        return $false
    }
    Write-Host ""
    foreach ($x in $d) {
        switch ($x.State) {
            'device'       { Write-Host "  [OK] $($x.Serial)  $($x.Model)  已连接可直接操作" -ForegroundColor Green }
            'unauthorized' { Write-Host "  [! ] $($x.Serial)  未授权 —— 去车机屏幕点「允许 USB 调试」" -ForegroundColor Yellow }
            'offline'      { Write-Host "  [! ] $($x.Serial)  离线 —— 拔插数据线，或选菜单 8 重启 adb 服务" -ForegroundColor Yellow }
            default        { Write-Host "  [? ] $($x.Serial)  状态: $($x.State)" -ForegroundColor Yellow }
        }
    }
    Write-Host ""
    Select-Device
    return (Test-Connected)
}

function Wait-Device {
    param([int]$Seconds = 60)

    $end = (Get-Date).AddSeconds($Seconds)
    Write-Host ""
    while ($true) {
        $left = [int][math]::Ceiling(($end - (Get-Date)).TotalSeconds)
        if ($left -lt 0) { $left = 0 }

        $d  = Get-AdbDevices
        $ok = @($d | Where-Object { $_.State -eq 'device' }).Count -gt 0
        $un = @($d | Where-Object { $_.State -eq 'unauthorized' }).Count -gt 0

        $msg = if ($ok) { '已连接' } elseif ($un) { '已识别但未授权，去车机屏幕点允许' } else { '未检测到设备' }
        Write-Host ("`r  等待中... 剩余 {0,2}s   状态: {1}   （按任意键停止）      " -f $left, $msg) -NoNewline

        if ($ok) {
            Write-Host ""
            Show-Status | Out-Null
            return $true
        }

        $pressed = $false
        try { if ([Console]::KeyAvailable) { $null = [Console]::ReadKey($true); $pressed = $true } } catch {}
        if ($pressed) {
            Write-Host "`n  已手动停止等待。"
            Show-Status | Out-Null
            return $false
        }

        if ($left -le 0) {
            Write-Host "`n  等待超时（已等 $Seconds 秒）。"
            Show-Status | Out-Null
            $more = Read-Host "  继续等？(y 再等 60 秒，其他键返回菜单)"
            if ($more -match '^(y|Y|yes)$') { return (Wait-Device -Seconds 60) }
            return $false
        }

        Start-Sleep -Milliseconds 1000
    }
}

function Get-EngineeringCode {
    param([datetime]$At = (Get-Date))
    # 车机工程模式码：#* + (月份+5) + 日期 + 小时(12 小时制，取 0~12，超过 12 就减 12)，三段不补零
    $now = $At
    $h = $now.Hour
    if ($h -gt 12) { $h = $h - 12 }
    return ('#*{0}{1}{2}' -f ($now.Month + 5), $now.Day, $h)
}

function Get-AppList {
    if (-not (Test-Path -LiteralPath $AppDir)) { return @() }
    return @(Get-ChildItem -LiteralPath $AppDir -Filter '*.apk' -File -ErrorAction SilentlyContinue | Sort-Object Name)
}

function Install-One {
    param([System.IO.FileInfo]$File)

    $mb = [math]::Round($File.Length / 1MB, 2)
    Write-Host "  安装中: $($File.Name)  ($mb MB)  —— 大文件可能要 1~3 分钟，中途别拔线" -ForegroundColor Cyan

    $res = Run-Adb @('install','-r','-d','-g', $File.FullName)
    Write-Host ""
    Write-Host $res -ForegroundColor DarkGray
    Write-Host ""

    if ($res -match 'Success') {
        Write-Host "  [成功] $($File.Name)" -ForegroundColor Green
        if ($File.Name -match '桌面|launcher|Launcher|dudu|嘟嘟|carLauncher') {
            Write-Host "  注意：第三方桌面装好后要到车机「设置 - 默认应用」里切桌面，否则看不到图标。" -ForegroundColor DarkGray
        }
        return $true
    }

    $hint = switch -Regex ($res) {
        'INSTALL_FAILED_USER_RESTRICTED'          { '车机禁止 USB 安装应用，需在工程模式里放开「允许安装未知来源/USB 安装」' }
        'INSTALL_FAILED_UPDATE_INCOMPATIBLE'      { '车机上已有同包名但签名不同的版本 —— 先卸载旧版（菜单 4）再装' }
        'INSTALL_FAILED_VERSION_DOWNGRADE'        { '版本降级被拒 —— 已加 -d，仍失败说明系统锁了，只能卸载旧版后装' }
        'INSTALL_FAILED_INSUFFICIENT_STORAGE'     { '车机存储空间不足，清理后再装' }
        'INSTALL_FAILED_OLDER_SDK'                { 'APK 要求的安卓版本比车机高，换低版本安装包' }
        'INSTALL_PARSE_FAILED'                    { 'APK 包损坏或不完整，重新下载' }
        'INSTALL_FAILED_TEST_ONLY'                { '安装包标记为 test-only，需要加 -t 参数（告诉我，我给你带 -t 的命令）' }
        'INSTALL_FAILED_ALREADY_EXISTS'           { '已存在同名应用且无法覆盖 —— 先卸载再装' }
        'no devices|device offline|not found'     { '连接掉了 —— 拔插线后选菜单 1 重新检测' }
        'Failure'                                 { '安装被系统拒绝，把上面那行错误原文发我，我判断原因' }
        default                                   { '未知结果，把上面输出发我' }
    }
    Write-Host "  [失败] $($File.Name)：$hint" -ForegroundColor Red
    return $false
}

function Install-Apk {
    param([string]$Path)

    if (-not (Test-Connected)) { Write-Host "  没连上设备，先解决连接问题。" -ForegroundColor Red; return }

    # 直接指定了路径（-Apk 参数或调用方传入）
    if (-not [string]::IsNullOrWhiteSpace($Path)) {
        $p = $Path.Trim().Trim('"').Trim("'")
        if (-not (Test-Path -LiteralPath $p)) { Write-Host "  文件不存在: $p" -ForegroundColor Red; return }
        Install-One -File (Get-Item -LiteralPath $p) | Out-Null
        return
    }

    # 列出 app 文件夹内容（每次进来都重新扫，中途往里丢新包也能看到）
    $list = Get-AppList
    Write-Host ""
    if ($list.Count -eq 0) {
        Write-Host "  app 文件夹里没有 .apk" -ForegroundColor Yellow
        Write-Host "  目录：$AppDir" -ForegroundColor DarkGray
    } else {
        Write-Host "  app 文件夹里的安装包（$($list.Count) 个）：" -ForegroundColor Cyan
        for ($i = 0; $i -lt $list.Count; $i++) {
            $mb = [math]::Round($list[$i].Length / 1MB, 2)
            Write-Host ("  {0,2}.  {1}   ({2} MB)" -f ($i + 1), $list[$i].Name, $mb)
        }
    }
    Write-Host ""
    Write-Host "  输入序号装单个 | 输入 all 装全部 | 输入其他 APK 完整路径（可拖入窗口）| 回车取消" -ForegroundColor DarkGray
    $ans = Read-Host "  你的输入"
    if ([string]::IsNullOrWhiteSpace($ans)) { return }
    $ans = $ans.Trim().Trim('"').Trim("'")

    if ($ans -match '^(all|ALL|a|A|全部)$') {
        if ($list.Count -eq 0) { Write-Host "  没有可装的包。" -ForegroundColor Yellow; return }
        $ok = 0; $bad = 0
        foreach ($f in $list) {
            if (-not (Test-Connected)) { Write-Host "  设备掉线，中止。" -ForegroundColor Red; break }
            Write-Host ""
            Write-Host "  [$($ok + $bad + 1)/$($list.Count)] $($f.Name)" -ForegroundColor DarkCyan
            if (Install-One -File $f) { $ok++ } else { $bad++ }
        }
        Write-Host ""
        Write-Host "  批量结束：成功 $ok 个，失败 $bad 个" -ForegroundColor $(if ($bad -eq 0) { 'Green' } else { 'Yellow' })
        return
    }

    if ($ans -match '^\d+$') {
        $n = [int]$ans
        if ($n -lt 1 -or $n -gt $list.Count) { Write-Host "  序号超出范围（1~$($list.Count)）" -ForegroundColor Red; return }
        Install-One -File $list[$n - 1] | Out-Null
        return
    }

    # 其他输入当作路径
    if (-not (Test-Path -LiteralPath $ans)) { Write-Host "  既不是序号也不是有效路径: $ans" -ForegroundColor Red; return }
    if ($ans -notmatch '\.apk$') { Write-Host "  这不是 .apk 文件: $ans" -ForegroundColor Red; return }
    Install-One -File (Get-Item -LiteralPath $ans) | Out-Null
}

function Get-ThirdPartyApps {
    # 一次 shell 调用拿全部：包名|版本号|APK大小(字节)，避免逐个包往返
    $cmd = 'for p in $(pm list packages -3 | cut -d: -f2); do path=$(pm path $p | head -1 | cut -d: -f2); ver=$(dumpsys package $p | grep -m1 versionName | cut -d= -f2); size=$(stat -c %s "$path" 2>/dev/null); echo "$p|$ver|$size"; done'
    $raw = Run-Adb @('shell', $cmd)
    $apps = @()
    foreach ($line in ($raw -split "\r?\n")) {
        if ($line -match '^([\w.]+)\|([^|]*)\|(\d*)$') {
            $sizeMB = if ($Matches[3]) { [math]::Round([long]$Matches[3] / 1MB, 1) } else { 0 }
            $apps += [pscustomobject]@{ Package = $Matches[1]; Version = $Matches[2].Trim(); SizeMB = $sizeMB }
        }
    }
    return @($apps | Sort-Object Package)
}

function List-ThirdParty {
    if (-not (Test-Connected)) { Write-Host "  没连上设备。" -ForegroundColor Red; return @() }
    $apps = @(Get-ThirdPartyApps)
    Write-Host ""
    if ($apps.Count -eq 0) { Write-Host "  当前没有第三方应用（车机是纯净状态）" -ForegroundColor Yellow; return @() }
    Write-Host "  已安装的第三方应用（$($apps.Count) 个）：" -ForegroundColor Cyan
    for ($i = 0; $i -lt $apps.Count; $i++) {
        Write-Host ("  {0,2}.  {1,-45}  v{2,-14}  {3} MB" -f ($i + 1), $apps[$i].Package, $apps[$i].Version, $apps[$i].SizeMB)
    }
    Write-Host ""
    return $apps
}

function Uninstall-App {
    if (-not (Test-Connected)) { Write-Host "  没连上设备。" -ForegroundColor Red; return }
    $apps = @(List-ThirdParty)
    if ($apps.Count -eq 0) { return }
    $ans = Read-Host "  输入要卸载的序号（也可整行粘贴包名，回车取消）"
    if ([string]::IsNullOrWhiteSpace($ans)) { return }
    $ans = $ans.Trim()
    $pkg = $null
    if ($ans -match '^\d+$') {
        $n = [int]$ans
        if ($n -lt 1 -or $n -gt $apps.Count) { Write-Host "  序号超出范围（1~$($apps.Count)）" -ForegroundColor Red; return }
        $pkg = $apps[$n - 1].Package
    } else {
        $pkg = $ans
    }
    $keep = Read-Host "  确认卸载 $pkg ？回车=直接卸载，输入 k=保留数据卸载，输入 n=取消"
    if ($keep -match '^(n|N|no)$') { Write-Host "  已取消。"; return }
    $keepData = ($keep -match '^(k|K)$')
    Write-Host "  正在卸载 $pkg ...$(if ($keepData) { '（保留数据）' })" -ForegroundColor Cyan
    $args1 = @('shell','pm','uninstall','--user','0')
    if ($keepData) { $args1 += '-k' }
    $args1 += $pkg
    $r1 = Run-Adb $args1
    Write-Host "  $r1" -ForegroundColor DarkGray
    if ($r1 -match 'Success') { Write-Host "  [成功] 已卸载" -ForegroundColor Green; return }
    $args2 = @('uninstall')
    if ($keepData) { $args2 += '-k' }
    $args2 += $pkg
    $r2 = Run-Adb $args2
    Write-Host "  $r2" -ForegroundColor DarkGray
    if ($r2 -match 'Success') { Write-Host "  [成功] 已卸载" -ForegroundColor Green }
    else { Write-Host "  [失败] 卸载被拒，可能是系统预装应用（冻结了也不影响使用）" -ForegroundColor Red }
}

function Show-CarInfo {
    if (-not (Test-Connected)) { Write-Host "  没连上设备。" -ForegroundColor Red; return }
    $props = [ordered]@{
        '厂商'       = 'ro.product.manufacturer'
        '型号'       = 'ro.product.model'
        '设备代号'   = 'ro.product.device'
        '安卓版本'   = 'ro.build.version.release'
        'SDK 等级'   = 'ro.build.version.sdk'
        '系统版本号' = 'ro.build.display.id'
        'CPU 架构'   = 'ro.product.cpu.abi'
    }
    Write-Host ""
    Write-Host "  车机信息（逐项读取，按任意键中断）" -ForegroundColor Cyan
    Write-Host "  ----------------------------"
    foreach ($k in $props.Keys) {
        $stopKeys = $false
        try { if ([Console]::KeyAvailable) { $null = [Console]::ReadKey($true); $stopKeys = $true } } catch {}
        if ($stopKeys) { Write-Host "  读取已中断。" -ForegroundColor Yellow; break }
        $v = Run-Adb @('shell','getprop',$props[$k])
        Write-Host ("  {0,-9}: {1}" -f $k, ($v -replace '\r?\n',''))
    }
    $stopKeys = $false
    try { if ([Console]::KeyAvailable) { $null = [Console]::ReadKey($true); $stopKeys = $true } } catch {}
    if (-not $stopKeys) {
        $sz = Run-Adb @('shell','wm','size')
        Write-Host ("  {0,-9}: {1}" -f '屏幕', ($sz -replace '\r?\n',' '))
    }
    Write-Host ""
}

function Save-Screenshot {
    if (-not (Test-Connected)) { Write-Host "  没连上设备。" -ForegroundColor Red; return }

    $name = "车机截图_{0}.png" -f (Get-Date -Format 'HHmmss')
    $dir  = if ($ScriptDir) { $ScriptDir } else { (Get-Location).Path }
    $dest = Join-Path $dir $name
    $tmp  = Join-Path $env:TEMP ("_sc_{0}.png" -f (Get-Date -Format 'HHmmssfff'))

    Write-Host "  正在截图..." -NoNewline

    # 方式一：exec-out 直出到本地文件，不经过车机文件系统，避开 /sdcard 权限和 stat 协议问题
    $serialArg = if ($script:Serial) { ' -s ' + $script:Serial } else { '' }
    $cmdLine = '"' + $ADB + '"' + $serialArg + ' exec-out screencap -p > "' + $tmp + '"'
    & cmd.exe /c $cmdLine 2>&1 | Out-Null

    $ok = $false
    if (Test-Path -LiteralPath $tmp) {
        $b = [System.IO.File]::ReadAllBytes($tmp)
        if ($b.Length -gt 10000 -and $b[0] -eq 0x89 -and $b[1] -eq 0x50) { $ok = $true }
    }

    # 方式二：车机落盘到 /data/local/tmp 再 pull
    if (-not $ok) {
        Write-Host " 直出失败，改走落盘方式..." -NoNewline
        $remote = '/data/local/tmp/_sc_tmp.png'
        Run-Adb @('shell','screencap','-p',$remote) | Out-Null
        Run-Adb @('pull',$remote,$tmp) | Out-Null
        Run-Adb @('shell','rm','-f',$remote) | Out-Null
        if (Test-Path -LiteralPath $tmp) {
            $b = [System.IO.File]::ReadAllBytes($tmp)
            if ($b.Length -gt 10000 -and $b[0] -eq 0x89) { $ok = $true }
        }
    }

    if ($ok) {
        Move-Item -LiteralPath $tmp -Destination $dest -Force
        Write-Host ""
        Write-Host "  已保存: $dest" -ForegroundColor Green
        Start-Process $dest
    } else {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        Write-Host ""
        Write-Host "  截图失败：两种方式都没拿到图像。" -ForegroundColor Red
        Write-Host "  可以先用菜单 7 手动跑：adb shell screencap -p /data/local/tmp/x.png，看车机返回什么" -ForegroundColor DarkGray
    }
}

function Invoke-Custom {
    if (-not (Test-Connected)) { Write-Host "  没连上设备。" -ForegroundColor Red; return }
    $c = Read-Host "  输入 adb shell 命令（回车取消；最长跑 20 秒，按任意键中止）"
    if ([string]::IsNullOrWhiteSpace($c)) { return }
    $parts = @()
    if ($script:Serial) { $parts += @('-s', $script:Serial) }
    $parts += @('shell') + ($c.Trim() -split '\s+')

    $job = Start-Job -ScriptBlock { param($adb, $a) & $adb @a 2>&1 | Out-String } -ArgumentList $ADB, $parts
    Write-Host "  执行中（按任意键中止）..." -NoNewline
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $stopped = $false
    while ($job.State -eq 'Running') {
        if ($sw.Elapsed.TotalSeconds -ge 20) { $stopped = $true; break }
        try { if ([Console]::KeyAvailable) { $null = [Console]::ReadKey($true); $stopped = $true; break } } catch {}
        Start-Sleep -Milliseconds 250
    }
    if ($job.State -eq 'Running') { Stop-Job $job -ErrorAction SilentlyContinue; Start-Sleep -Milliseconds 400 }
    Write-Host ""
    if ($stopped -and $sw.Elapsed.TotalSeconds -ge 20) {
        Write-Host "  已强制结束（满 20 秒）。logcat 这类持续输出命令请加 -d 或过滤条件，例如 adb shell logcat -d -t 100" -ForegroundColor Yellow
    } elseif ($stopped) {
        Write-Host "  已手动中止。" -ForegroundColor Yellow
    }
    $out = Receive-Job $job -ErrorAction SilentlyContinue
    Remove-Job $job -Force -ErrorAction SilentlyContinue
    Write-Host ""
    if ($out) { Write-Host ($out | Out-String).Trim() -ForegroundColor DarkGray } else { Write-Host "  （无输出）" -ForegroundColor DarkGray }
    Write-Host ""
}

function Test-Root {
    if (-not (Test-Connected)) { Write-Host "  没连上设备。" -ForegroundColor Red; return }

    Write-Host ""
    Write-Host "  检测 root 权限" -ForegroundColor Cyan
    Write-Host "  ----------------------------"

    $id  = (Run-Adb @('shell','id'))                 -replace '\r?\n', ' '
    $dbg = (Run-Adb @('shell','getprop','ro.debuggable')) -replace '\r?\n', ''
    $sec = (Run-Adb @('shell','getprop','ro.secure'))     -replace '\r?\n', ''
    Write-Host "  当前身份     : $id"
    Write-Host "  ro.debuggable: $dbg    ro.secure: $sec"

    # 两个属性组合起来基本能预判 adb root 有没有戏
    $guess = if ($dbg -eq '1' -and $sec -eq '0') {
        '工程版(userdebug)特征明显，adb root 大概率能成'
    } elseif ($dbg -eq '1') {
        'debuggable 已开，但 ro.secure=1 可能仍然挡住提权，下面实测'
    } elseif ($sec -eq '0') {
        'secure 已关，但 debuggable 没开，成功率偏低'
    } else {
        '正式版特征(0/1)，adb root 基本没戏'
    }
    Write-Host "  预判         : $guess" -ForegroundColor DarkGray

    if ($id -match 'uid=0\(root\)') {
        Write-Host "  [结论] 当前就是 root，功能全部可用" -ForegroundColor Green
        return
    }

    Write-Host ""
    Write-Host "  尝试 adb root（adbd 会重启，连接可能断开几秒）" -ForegroundColor DarkCyan
    $r = (Run-Adb @('root')) -replace '\r?\n', ' '
    Write-Host "  返回: $r" -ForegroundColor DarkGray
    $refused = $false
    if ($r -match '(?i)cannot run as root|production build|remount failed') {
        $refused = $true
        Write-Host "  adb root 被系统拒绝（固件关闭了 debug 提权），跳过等待" -ForegroundColor Yellow
    }

    $became = $false
    $id2    = ''
    if (-not $refused) {
        Write-Host "  等待 adbd 重启..." -NoNewline
        $deadline = (Get-Date).AddSeconds(25)
        while ((Get-Date) -lt $deadline) {
            Start-Sleep -Milliseconds 1200
            $d = @(Get-AdbDevices | Where-Object { $_.State -eq 'device' })
            if ($d.Count -gt 0) {
                $id2 = (Run-Adb @('shell','id')) -replace '\r?\n', ' '
                if ($id2 -match 'uid=0\(root\)') { $became = $true; break }
            }
        }
        Write-Host ""
        if (-not $became -and -not (Test-Connected)) {
            Write-Host "  设备一直没回来，可能 adbd 重启后连接掉了，拔插一次数据线再选 1。" -ForegroundColor Yellow
        }
    }

    if ($became) {
        Write-Host "  [结论] adb root 成功：$id2" -ForegroundColor Green
        Write-Host "  可做：冻结预装应用、改 DPI、读写系统分区、装系统级应用" -ForegroundColor DarkGray
        Write-Host "  注意：车机重启后 root 失效，需要再跑一次本项。" -ForegroundColor DarkGray
        return
    }

    Write-Host "  尝试 su（设备上若装了 root 管理会响应）..." -NoNewline
    $su = (Run-Adb @('shell','su','-c','id')) -replace '\r?\n', ' '
    Write-Host ""
    if ($su -match 'uid=0\(root\)') {
        Write-Host "  [结论] 有 su 可用（部分操作会在车机上弹授权）" -ForegroundColor Green
        return
    }

    Write-Host ""
    Write-Host "  [结论] 没拿到 root。" -ForegroundColor Yellow
    Write-Host "  userdebug 系统一般允许 adb root，被拒说明车厂固件里关了；" -ForegroundColor DarkGray
    Write-Host "  不影响其他功能：装应用、截图、冻结用户应用都不需要 root。" -ForegroundColor DarkGray
}

function Reset-Adb {
    Write-Host "  重启 adb 服务..." -NoNewline
    & $ADB kill-server 2>&1 | Out-Null
    Start-Sleep -Milliseconds 600
    & $ADB start-server 2>&1 | Out-Null
    Start-Sleep -Milliseconds 600
    if (Test-Connected) { if ($script:Serial) { & $ADB -s $script:Serial reconnect device 2>&1 | Out-Null } else { & $ADB reconnect device 2>&1 | Out-Null } }
    Write-Host " 完成" -ForegroundColor Green
    Show-Status | Out-Null
}

function Export-Diagnostics {
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $dest = Join-Path $ScriptDir "geely-adb-diagnostics_$stamp.log"
    $lines = @()
    $lines += "geely-adb 诊断日志  版本 $Version  生成时间 $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
    $lines += "PowerShell: $($PSVersionTable.PSVersion)  系统: $([System.Environment]::OSVersion.VersionString)"
    $lines += "adb 路径: $ADB"
    $lines += "adb 版本:"; $lines += (Run-Adb @('version'))
    $lines += ""; $lines += "设备列表 (adb devices -l):"; $lines += (Run-Adb @('devices','-l'))
    $lines += "当前选定设备: $(if ($script:Serial) { $script:Serial } else { '未选定' })"
    $lines += "工程模式码: 当前 $(Get-EngineeringCode)，下一小时 $(Get-EngineeringCode -At (Get-Date).AddHours(1))"
    if (Test-Connected) {
        $lines += ""; $lines += "车机信息:"
        foreach ($prop in @('ro.product.manufacturer','ro.product.model','ro.product.device','ro.build.version.release','ro.build.version.sdk','ro.build.display.id','ro.product.cpu.abi','ro.debuggable','ro.secure')) {
            $lines += "  $prop = $((Run-Adb @('shell','getprop',$prop)) -replace '\r?\n','')"
        }
        $lines += "  屏幕 = $((Run-Adb @('shell','wm','size')) -replace '\r?\n',' ')"
        $lines += ""; $lines += "第三方应用 (pm list packages -3):"
        $lines += (Run-Adb @('shell','pm','list','packages','-3'))
    } else {
        $lines += ""; $lines += "未连接设备，跳过车机信息采集。"
    }
    $lines -join "`r`n" | Out-File -LiteralPath $dest -Encoding UTF8
    Write-Host "  诊断日志已保存: $dest" -ForegroundColor Green
    Write-Host "  报错求助时把这个文件发给对方即可，不含账号密码。" -ForegroundColor DarkGray
}

# ---------------- 入口 ----------------
if ($Apk) { if (-not (Show-Status)) { Wait-Device | Out-Null }; Install-Apk -Path $Apk; return }
if ($Check) { Show-Status | Out-Null; return }

try { Clear-Host } catch {}
Write-Host ""
Write-Host "  吉利车机 ADB 助手 · geely-adb  v$Version" -ForegroundColor Cyan
Write-Host "  adb: $ADB   [$AdbSource]"
$nextHour = (Get-Date).AddHours(1)
Write-Host "  工程模式码: $(Get-EngineeringCode)   （下一小时 $($nextHour.ToString('HH')):00 起用 $(Get-EngineeringCode -At $nextHour)，临近整点输不进就等新码）" -ForegroundColor DarkCyan
$apkCount = (Get-AppList).Count
if (Test-Path -LiteralPath $AppDir) {
    Write-Host "  app 目录: $AppDir  （$apkCount 个安装包）"
} else {
    Write-Host "  app 目录: 未创建（需要装包就先新建 $AppDir）" -ForegroundColor Yellow
}
Write-Host "  ----------------------------"
$online = Show-Status

while ($true) {
    Write-Host ""
    Write-Host "  1 等待设备(60s/可按键停)  2 安装APK(app目录)"
    Write-Host "  3 查看第三方应用           4 卸载应用"
    Write-Host "  5 车机信息                 6 截图保存"
    Write-Host "  7 执行自定义命令           8 重启 adb 服务"
    Write-Host "  9 检测 root 权限           10 导出诊断日志"
    Write-Host "  0 退出"
    Write-Host ""
    $sel = Read-Host "  选择"
    switch ($sel.Trim()) {
        '1' { Wait-Device | Out-Null }
        '2' { Install-Apk }
        '3' { List-ThirdParty }
        '4' { Uninstall-App }
        '5' { Show-CarInfo }
        '6' { Save-Screenshot }
        '7' { Invoke-Custom }
        '8' { Reset-Adb }
        '9' { Test-Root }
        '10' { Export-Diagnostics }
        '0' { return }
        default { Write-Host "  没有这个选项" -ForegroundColor Yellow }
    }
}

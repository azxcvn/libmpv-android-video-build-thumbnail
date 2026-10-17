<#
.SYNOPSIS
    重新生成 mpv 缩略图补丁 buildscripts/patches/mpv/mk_thumbnail.patch。

.DESCRIPTION
    上游 mpv 换 commit 后，旧的 mk_thumbnail.patch 很可能对不上新的源码。
    本脚本用「旧补丁」作为唯一真源（提取缩略图声明行与 thumbnail.c 全文），
    从 mpv 上游拉取目标 commit 的 include/mpv/client.h 与 meson.build，
    按固定锚点拼装出新的 unified diff，直接覆盖写入补丁文件。

    不依赖任何本地 mpv 源码树，也不需要 git diff —— 因此补丁头里永远不会
    混进 Windows 绝对路径（这是本脚本存在的主要理由）。

    只认旧补丁里的 "+" 行，所以务必先确保旧补丁本身是完整正确的。

.PARAMETER Sha
    目标 mpv commit（40 位小写哈希）。省略时自动读取
    buildscripts/include/depinfo.sh 里的 v_mpv。

.PARAMETER SkipVerify
    跳过生成后的自检。默认会拿目标 commit 的真实 client.h / meson.build
    在临时目录里跑一遍 git apply --check。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\tools\gen_patch.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\tools\gen_patch.ps1 -Sha 7e4cb538a3f30d25920ad8e87ba6571540fb729f

.NOTES
    需要能访问 raw.githubusercontent.com。
    输出 UTF-8（无 BOM）、LF 换行，与 git apply 的期望一致。
#>
[CmdletBinding()]
param(
    [string]$Sha,
    [switch]$SkipVerify
)

$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent $PSScriptRoot
$DepInfo  = Join-Path $RepoRoot 'buildscripts\include\depinfo.sh'
$Patch    = Join-Path $RepoRoot 'buildscripts\patches\mpv\mk_thumbnail.patch'

foreach ($f in @($DepInfo, $Patch)) {
    if (-not (Test-Path $f)) { throw "找不到必需文件: $f" }
}

# ---------- 0) 决定目标 commit ----------
if (-not $Sha) {
    $hit = Select-String -Path $DepInfo -Pattern '^v_mpv=([0-9a-f]{40})\s*$' | Select-Object -First 1
    if (-not $hit) { throw "无法从 $DepInfo 读取 v_mpv（期望 40 位哈希）" }
    $Sha = $hit.Matches[0].Groups[1].Value
    Write-Host "目标 commit 取自 depinfo.sh 的 v_mpv: $Sha"
} else {
    Write-Host "目标 commit 由 -Sha 指定: $Sha"
}
if ($Sha -notmatch '^[0-9a-f]{40}$') { throw "Sha 必须是小写 40 位 commit 哈希，实际为: $Sha" }

$Base = "https://raw.githubusercontent.com/mpv-player/mpv/$Sha"

# ---------- 1) 从旧补丁里取出「声明行」与「thumbnail.c 全文」 ----------
$oldLines = [System.IO.File]::ReadAllLines($Patch)
$decls = New-Object System.Collections.Generic.List[string]
$thumb = New-Object System.Collections.Generic.List[string]
$section = ''
foreach ($l in $oldLines) {
    if ($l -match '^diff --git a/(.+?) b/') { $section = $Matches[1]; continue }
    if ($l -match '^(\+\+\+|---|@@|index |new file)') { continue }
    if ($l.StartsWith('+')) {
        $c = $l.Substring(1)
        if ($section -like '*client.h')          { $decls.Add($c) }
        elseif ($section -like '*thumbnail.c')   { $thumb.Add($c) }
    }
}
if ($decls.Count -eq 0 -or $thumb.Count -eq 0) {
    throw "从旧补丁提取失败（声明 $($decls.Count) 行 / thumbnail.c $($thumb.Count) 行），请先确认补丁内容完整"
}
Write-Host "提取自旧补丁：声明 $($decls.Count) 行，thumbnail.c $($thumb.Count) 行"

# mpv 新版布局是 include/mpv/client.h，老补丁里写的是 "client.h"
for ($i = 0; $i -lt $thumb.Count; $i++) {
    if ($thumb[$i] -eq '#include "client.h"') { $thumb[$i] = '#include "mpv/client.h"' }
}

# ---------- 2) 拉取目标 commit 的 client.h / meson.build ----------
function Get-RemoteText([string]$Url) {
    $r = Invoke-WebRequest -Uri $Url -Headers @{ 'User-Agent' = 'dsh' } -TimeoutSec 60 -UseBasicParsing
    return ($r.Content -replace "`r`n", "`n")
}

function Split-TextLines([string]$Text) {
    if ($Text.EndsWith("`n")) { $Text = $Text.Substring(0, $Text.Length - 1) }
    return ,$Text.Split("`n")
}

Write-Host "拉取 client.h ..."
$chLines = Split-TextLines (Get-RemoteText "$Base/include/mpv/client.h")
Write-Host "拉取 meson.build ..."
$mbLines = Split-TextLines (Get-RemoteText "$Base/meson.build")

# ---------- 3) client.h：在 #endif 之后、#ifdef __cplusplus 之前插入声明 ----------
$anchor1 = '#define mpv_get_wakeup_pipe pfn_mpv_get_wakeup_pipe'
$i1 = [array]::IndexOf($chLines, $anchor1)
if ($i1 -lt 0) { throw "client.h 锚点未找到: $anchor1" }

# 锚点之后固定是：空行、#endif、空行、#ifdef __cplusplus
$insertAt = $i1 + 4
if ($chLines[$insertAt] -ne '#ifdef __cplusplus') {
    throw "client.h 插入点不对，期望 '#ifdef __cplusplus'，实际是: [$($chLines[$insertAt])]"
}

$aStart = [Math]::Max(0, $i1 - 2)
$aEnd   = [Math]::Min($chLines.Length - 1, $insertAt + 3)
$chChunk = $chLines[$aStart..$aEnd]

# 声明块（含它自己的尾部空行）原样搬过来，不再额外插一个空行 ——
# 这样输出与历史补丁逐字节一致，hunk 计数也可预期。
$chBody = New-Object System.Collections.Generic.List[string]
for ($k = 0; $k -lt $chChunk.Length; $k++) {
    if (($aStart + $k) -eq $insertAt) {
        foreach ($d in $decls) { $chBody.Add('+' + $d) }
    }
    $chBody.Add(' ' + $chChunk[$k])
}

$chHunk = New-Object System.Collections.Generic.List[string]
$chHunk.Add(('@@ -{0},{1} +{0},{2} @@ MPV_DEFINE_SYM_PTR(mpv_get_wakeup_pipe)' -f `
    ($aStart + 1), $chChunk.Length, ($chChunk.Length + $decls.Count)))
$chHunk.AddRange($chBody)

# ---------- 4) meson.build：注册 player/thumbnail.c，链接 liblog ----------
$anchors = @(
    @{ Line = "    'misc/bstr.c',";                             Add = "    'player/thumbnail.c',";             Ctx = 'sources = files(' },
    @{ Line = "    dependencies += cc.find_library('android')"; Add = "    dependencies += cc.find_library('log')"; Ctx = 'endif' }
)

$mbHunk = New-Object System.Collections.Generic.List[string]
foreach ($a in $anchors) {
    $idx = [array]::IndexOf($mbLines, $a.Line)
    if ($idx -lt 0) { throw "meson.build 锚点未找到: $($a.Line)" }
    $s = [Math]::Max(0, $idx - 3)
    $e = [Math]::Min($mbLines.Length - 1, $idx + 3)
    $chunk = $mbLines[$s..$e]
    $mbHunk.Add(('@@ -{0},{1} +{0},{2} @@ {3}' -f ($s + 1), $chunk.Length, ($chunk.Length + 1), $a.Ctx))
    for ($k = 0; $k -lt $chunk.Length; $k++) {
        $mbHunk.Add(' ' + $chunk[$k])
        if (($s + $k) -eq $idx) { $mbHunk.Add('+' + $a.Add) }
    }
}

# ---------- 5) 拼装补丁 ----------
$out = New-Object System.Collections.Generic.List[string]
$out.Add('diff --git a/include/mpv/client.h b/include/mpv/client.h')
$out.Add('--- a/include/mpv/client.h')
$out.Add('+++ b/include/mpv/client.h')
$out.AddRange($chHunk)
$out.Add('diff --git a/meson.build b/meson.build')
$out.Add('--- a/meson.build')
$out.Add('+++ b/meson.build')
$out.AddRange($mbHunk)
$out.Add('diff --git a/player/thumbnail.c b/player/thumbnail.c')
$out.Add('new file mode 100644')
$out.Add('--- /dev/null')
$out.Add('+++ b/player/thumbnail.c')
$out.Add('@@ -0,0 +1,' + $thumb.Count + ' @@')
foreach ($t in $thumb) { $out.Add('+' + $t) }

$text = ($out -join "`n") + "`n"
$enc = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($Patch, $text, $enc)

$hunks = @($out | Where-Object { $_.StartsWith('@@') }).Count
Write-Host "已写入: $Patch"
Write-Host "  hunk 数: $hunks  字节: $((Get-Item $Patch).Length)"

if ($SkipVerify) {
    Write-Host '已跳过自检（-SkipVerify）'
    return
}

# ---------- 6) 自检：零克隆验证补丁能在目标源码上干净应用 ----------
# 补丁只涉及 include/mpv/client.h、meson.build 和新增的 player/thumbnail.c，
# 所以只需要前两个文件就能让 git apply 判定上下文是否吻合。
$gitExe = (Get-Command git -ErrorAction SilentlyContinue).Source
if (-not $gitExe) { throw '自检需要 git，但 PATH 里找不到；确定不做自检请加 -SkipVerify' }

$tmp = Join-Path $env:TEMP ('gen_patch_verify_' + [guid]::NewGuid().ToString('N'))
try {
    New-Item -ItemType Directory -Force -Path (Join-Path $tmp 'include\mpv') | Out-Null
    $plainUtf8 = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText((Join-Path $tmp 'include\mpv\client.h'), ($chLines -join "`n") + "`n", $plainUtf8)
    [System.IO.File]::WriteAllText((Join-Path $tmp 'meson.build'), ($mbLines -join "`n") + "`n", $plainUtf8)
    & $gitExe -C $tmp init -q | Out-Null

    $check = & $gitExe -C $tmp apply --check $Patch 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Host '自检失败：补丁对不上目标 commit 的源码' -ForegroundColor Red
        $check | ForEach-Object { Write-Host "  $_" }
        throw "git apply --check 失败（exit $LASTEXITCODE）"
    }
    Write-Host "自检通过：补丁可在 mpv $Sha 的源码上干净应用" -ForegroundColor Green
} finally {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

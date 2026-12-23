#Requires -Version 5.1
<#
    معاينة الموقع محليًا
    ==========================================
    الموقع يستخدم روابط نظيفة مثل /articles و /wanas،
    وهذه تحتاج خادمًا يفتح index.html لكل مجلد،
    فلا تعمل بالضغط المزدوج على الملفات.

    هذا الملف يشغّل خادمًا صغيرًا على جهازك ويفتح المتصفح.
    لا تشغّليه مباشرة؛ شغّلي preview.bat.
    للإيقاف: أغلقي النافذة السوداء أو اضغطي Ctrl + C فيها.
#>

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$port = 8080

# منفذ مشغول؟ جرّبي التالي
while ($true) {
    $busy = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue
    if (-not $busy) { break }
    $port++
    if ($port -gt 8100) { Write-Host 'لا يوجد منفذ متاح.' -ForegroundColor Red; exit 1 }
}

$types = @{
    '.html' = 'text/html; charset=utf-8'
    '.css'  = 'text/css; charset=utf-8'
    '.js'   = 'application/javascript; charset=utf-8'
    '.json' = 'application/json; charset=utf-8'
    '.txt'  = 'text/plain; charset=utf-8'
    '.png'  = 'image/png'
    '.jpg'  = 'image/jpeg'
    '.jpeg' = 'image/jpeg'
    '.webp' = 'image/webp'
    '.svg'  = 'image/svg+xml'
    '.ico'  = 'image/x-icon'
    '.woff' = 'font/woff'
    '.woff2'= 'font/woff2'
}

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://127.0.0.1:$port/")
$listener.Start()

$url = "http://127.0.0.1:$port/"
Write-Host ''
Write-Host '=== معاينة موقع قمر ريشي ===' -ForegroundColor Cyan
Write-Host ''
Write-Host "   الموقع الشخصي : $url"
Write-Host "   مبادرة وَنَس   : ${url}wanas/"
Write-Host "   المقالات      : ${url}articles/"
Write-Host ''
Write-Host 'للإيقاف: أغلقي هذه النافذة.' -ForegroundColor DarkGray
Write-Host ''

Start-Process $url

try {
    while ($listener.IsListening) {
        $ctx = $listener.GetContext()
        $rel = [System.Uri]::UnescapeDataString($ctx.Request.Url.AbsolutePath).TrimStart('/')
        $path = Join-Path $root $rel

        # مجلد؟ افتحي index.html بداخله — هذا ما يجعل الروابط النظيفة تعمل
        if ($rel -eq '' -or (Test-Path $path -PathType Container)) {
            $path = Join-Path $path 'index.html'
        }

        if (Test-Path $path -PathType Leaf) {
            $ext = [System.IO.Path]::GetExtension($path).ToLower()
            $ctx.Response.ContentType = if ($types.ContainsKey($ext)) { $types[$ext] } else { 'application/octet-stream' }
            $ctx.Response.Headers.Add('Cache-Control', 'no-store')
            $bytes = [System.IO.File]::ReadAllBytes($path)
            $ctx.Response.ContentLength64 = $bytes.Length
            $ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length)
        } else {
            $ctx.Response.StatusCode = 404
            $msg = [System.Text.Encoding]::UTF8.GetBytes('<meta charset="utf-8"><h1>404</h1><p>الصفحة غير موجودة.</p>')
            $ctx.Response.ContentType = 'text/html; charset=utf-8'
            $ctx.Response.OutputStream.Write($msg, 0, $msg.Length)
        }
        $ctx.Response.Close()
    }
} finally {
    $listener.Stop()
    $listener.Close()
}

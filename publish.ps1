#Requires -Version 5.1
<#
    توليد فهرس المكتبة المعرفية
    ==========================================
    يقرأ ملفات المقالات في مجلد articles/ ويستخرج من كل ملف
    بطاقة الفهرسة (وسوم article:*)، ثم يكتب الفهرس في:
        data/articles.json   الفهرس بصيغة JSON
        data/articles.js     النسخة التي يقرأها الموقع

    لا تشغّلي هذا الملف مباشرة؛ شغّلي publish.bat.
#>

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$articlesDir = Join-Path $root 'articles'
$dataDir = Join-Path $root 'data'

$utf8 = New-Object System.Text.UTF8Encoding $false

function Read-TextFile([string]$path) {
    return [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
}

# يقرأ قيمة وسم <meta name="article:KEY" content="...">
function Get-ArticleMeta([string]$html, [string]$key) {
    $tag = [regex]::Match(
        $html,
        '<meta[^>]*name\s*=\s*"article:' + [regex]::Escape($key) + '"[^>]*>',
        'IgnoreCase'
    )
    if (-not $tag.Success) { return '' }

    $content = [regex]::Match($tag.Value, 'content\s*=\s*"([^"]*)"', 'IgnoreCase')
    if (-not $content.Success) { return '' }

    $value = $content.Groups[1].Value
    # فكّ رموز HTML التي قد تظهر داخل النص
    $value = $value -replace '&quot;', '"'
    $value = $value -replace '&#39;', "'"
    $value = $value -replace '&lt;', '<'
    $value = $value -replace '&gt;', '>'
    $value = $value -replace '&amp;', '&'
    return $value.Trim()
}

# تحويل نص إلى سلسلة JSON مع إبقاء العربية مقروءة
function ConvertTo-JsonText([string]$s) {
    if ($null -eq $s) { $s = '' }
    $s = $s -replace '\\', '\\'
    $s = $s -replace '"', '\"'
    $s = $s -replace "`r", ''
    $s = $s -replace "`n", '\n'
    $s = $s -replace "`t", '\t'
    return '"' + $s + '"'
}

Write-Host ''
Write-Host '=== تحديث فهرس المكتبة المعرفية ===' -ForegroundColor Cyan
Write-Host ''

# ---------- السلاسل ----------
$seriesPath = Join-Path $dataDir 'series.json'
if (-not (Test-Path $seriesPath)) {
    Write-Host "لم يُعثر على الملف: data/series.json" -ForegroundColor Red
    exit 1
}
try {
    $series = Read-TextFile $seriesPath | ConvertFrom-Json
} catch {
    Write-Host "خطأ في صياغة data/series.json — راجعي الفواصل والأقواس." -ForegroundColor Red
    exit 1
}
$seriesNames = @($series | ForEach-Object { $_.name })

# ---------- المقالات ----------
if (-not (Test-Path $articlesDir)) {
    Write-Host "لم يُعثر على مجلد articles/" -ForegroundColor Red
    exit 1
}

# index.html هي صفحة فهرس المقالات لا مقالًا، و_TEMPLATE قالب
$files = Get-ChildItem -Path $articlesDir -Filter '*.html' |
         Where-Object { $_.Name -ne '_TEMPLATE.html' -and $_.Name -ne 'index.html' } |
         Sort-Object Name

$items = @()
$skipped = @()
$warnings = @()

foreach ($file in $files) {
    $slug = [System.IO.Path]::GetFileNameWithoutExtension($file.Name)
    $html = Read-TextFile $file.FullName

    $title = Get-ArticleMeta $html 'title'
    if ([string]::IsNullOrWhiteSpace($title)) {
        $skipped += $file.Name
        continue
    }

    $seriesName = Get-ArticleMeta $html 'series'
    $date = Get-ArticleMeta $html 'date'
    $excerpt = Get-ArticleMeta $html 'excerpt'
    $status = Get-ArticleMeta $html 'status'
    if ([string]::IsNullOrWhiteSpace($status)) { $status = 'published' }

    if ($seriesName -and ($seriesNames -notcontains $seriesName)) {
        $warnings += "$($file.Name): السلسلة «$seriesName» غير معرّفة في data/series.json"
    }
    if ($date -notmatch '^\d{4}-\d{2}-\d{2}$') {
        $warnings += "$($file.Name): التاريخ «$date» ليس بصيغة سنة-شهر-يوم"
    }
    if ([string]::IsNullOrWhiteSpace($excerpt)) {
        $warnings += "$($file.Name): لا يوجد ملخص (article:excerpt)"
    }

    $items += [pscustomobject]@{
        slug    = $slug
        title   = $title
        series  = $seriesName
        date    = $date
        excerpt = $excerpt
        status  = $status
    }
}

# الأحدث أولًا
$items = @($items | Sort-Object -Property date -Descending)

# ---------- بناء JSON ----------
$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine('{')
[void]$sb.AppendLine('  "seriesList": [')
for ($i = 0; $i -lt $series.Count; $i++) {
    $s = $series[$i]
    $comma = if ($i -lt $series.Count - 1) { ',' } else { '' }
    [void]$sb.AppendLine('    {')
    [void]$sb.AppendLine('      "name": '   + (ConvertTo-JsonText $s.name)   + ',')
    [void]$sb.AppendLine('      "kicker": ' + (ConvertTo-JsonText $s.kicker) + ',')
    [void]$sb.AppendLine('      "text": '   + (ConvertTo-JsonText $s.text))
    [void]$sb.AppendLine('    }' + $comma)
}
[void]$sb.AppendLine('  ],')
[void]$sb.AppendLine('  "articles": [')
for ($i = 0; $i -lt $items.Count; $i++) {
    $a = $items[$i]
    $comma = if ($i -lt $items.Count - 1) { ',' } else { '' }
    [void]$sb.AppendLine('    {')
    [void]$sb.AppendLine('      "slug": '    + (ConvertTo-JsonText $a.slug)    + ',')
    [void]$sb.AppendLine('      "title": '   + (ConvertTo-JsonText $a.title)   + ',')
    [void]$sb.AppendLine('      "series": '  + (ConvertTo-JsonText $a.series)  + ',')
    [void]$sb.AppendLine('      "date": '    + (ConvertTo-JsonText $a.date)    + ',')
    [void]$sb.AppendLine('      "excerpt": ' + (ConvertTo-JsonText $a.excerpt) + ',')
    [void]$sb.AppendLine('      "status": '  + (ConvertTo-JsonText $a.status))
    [void]$sb.AppendLine('    }' + $comma)
}
[void]$sb.AppendLine('  ]')
[void]$sb.AppendLine('}')

$json = $sb.ToString()

$header = @"
/* ملف مولَّد تلقائيًا — لا تعدّليه بيدك.
   يُعاد بناؤه في كل مرة تشغّلين فيها publish.bat
   المصدر: وسوم article:* داخل ملفات مجلد articles/
   وملف السلاسل data/series.json
   آخر تحديث: $(Get-Date -Format 'yyyy-MM-dd HH:mm') */
window.ARTICLES_DATA =
"@

[System.IO.File]::WriteAllText((Join-Path $dataDir 'articles.json'), $json, $utf8)
[System.IO.File]::WriteAllText((Join-Path $dataDir 'articles.js'), ($header + $json + ';' + [Environment]::NewLine), $utf8)

# ---------- التقرير ----------
$published = @($items | Where-Object { $_.status -eq 'published' })
$drafts = @($items | Where-Object { $_.status -ne 'published' })

Write-Host ("منشور: {0}" -f $published.Count) -ForegroundColor Green
foreach ($a in $published) {
    Write-Host ("   {0}  —  {1}" -f $a.date, $a.title)
}

if ($drafts.Count -gt 0) {
    Write-Host ''
    Write-Host ("مسودات (لن تظهر على الموقع): {0}" -f $drafts.Count) -ForegroundColor DarkYellow
    foreach ($a in $drafts) { Write-Host ("   {0}" -f $a.title) }
}

if ($skipped.Count -gt 0) {
    Write-Host ''
    Write-Host 'ملفات بلا بطاقة فهرسة فتُجوهلت:' -ForegroundColor DarkYellow
    foreach ($f in $skipped) { Write-Host ("   {0}" -f $f) }
}

if ($warnings.Count -gt 0) {
    Write-Host ''
    Write-Host 'تنبيهات:' -ForegroundColor Yellow
    foreach ($w in $warnings) { Write-Host ("   {0}" -f $w) }
}

Write-Host ''
Write-Host 'تم تحديث data/articles.js و data/articles.json' -ForegroundColor Cyan
Write-Host 'افتحي الموقع واعملي تحديثًا قسريًا (Ctrl + Shift + R).'
Write-Host ''

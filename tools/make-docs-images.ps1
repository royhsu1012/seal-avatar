# 產生 README 用的說明圖（docs\hero.png、expressions.png、head-motion.png、layers.png）。
# 需要：本機伺服器開著（start-server.bat）、已安裝 Chrome。換圖或改表情後重跑一次即可。
# 用法：powershell -ExecutionPolicy Bypass -File tools\make-docs-images.ps1 [-Port 8788]
param([int]$Port = 8788)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$root  = Split-Path $PSScriptRoot -Parent
$art   = Join-Path $root 'art'
$out   = Join-Path $root 'docs'
$shots = Join-Path $env:TEMP 'seal-docs-shots'
New-Item -ItemType Directory -Force $out, $shots | Out-Null

$chrome = $null
foreach ($hive in 'HKCU', 'HKLM') {
  $k = Get-ItemProperty "${hive}:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe" -ErrorAction SilentlyContinue
  if ($k -and $k.'(default)') { $chrome = $k.'(default)'; break }
}
if (-not $chrome) { throw '找不到 Chrome，請先安裝或改這支腳本的 $chrome 路徑' }
try { Invoke-WebRequest -Uri "http://localhost:$Port/index.html" -UseBasicParsing -TimeoutSec 3 | Out-Null }
catch { throw "本機伺服器沒開（localhost:$Port），請先執行 start-server.bat" }

# ---- 1. 用無頭 Chrome 以固定姿勢截圖（1024 x 1024）----
$base = "http://localhost:$Port/index.html?ui=0"
$poses = @(
  @{ n = 'idle';       q = 'bg=soft&pose=yaw:0' },
  @{ n = 'talking';    q = 'bg=soft&pose=jaw:0.6,state:talking' },
  @{ n = 'happy';      q = 'bg=soft&pose=smile:1,state:happy' },
  @{ n = 'surprised';  q = 'bg=soft&pose=jaw:1,state:surprised' },
  @{ n = 'sad';        q = 'bg=soft&pose=sad:1,state:sad' },
  @{ n = 'sleep';      q = 'bg=soft&pose=blinkL:1,blinkR:1,state:sleep' },
  @{ n = 'yaw-l';      q = 'bg=soft&pose=yaw:-1' },
  @{ n = 'yaw-r';      q = 'bg=soft&pose=yaw:1' },
  @{ n = 'pitch-up';   q = 'bg=soft&pose=pitch:-1' },
  @{ n = 'roll';       q = 'bg=soft&pose=roll:9' },
  @{ n = 'idle-alpha'; q = 'bg=transparent&pose=yaw:0' }
)
foreach ($p in $poses) {
  $png = Join-Path $shots ($p.n + '.png')
  if (Test-Path $png) { Remove-Item $png }
  Start-Process $chrome -Wait -ArgumentList @('--headless=new', '--default-background-color=00000000',
    '--window-size=1024,1024', '--hide-scrollbars', "--screenshot=$png", "$base&$($p.q)")
  if (-not (Test-Path $png)) { throw "截圖失敗：$($p.n)" }
  Write-Host "截圖 $($p.n)"
}

# ---- 2. 用 System.Drawing 拼成說明圖 ----
$font   = New-Object System.Drawing.Font('Microsoft JhengHei UI', 20, [System.Drawing.FontStyle]::Bold)
$fontS  = New-Object System.Drawing.Font('Microsoft JhengHei UI', 15, [System.Drawing.FontStyle]::Bold)
$ink    = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 58, 68, 80))
$pill   = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(190, 255, 255, 255))
$cellBg = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 236, 239, 243))
$attr   = New-Object System.Drawing.Imaging.ImageAttributes
$attr.SetWrapMode([System.Drawing.Drawing2D.WrapMode]::TileFlipXY)

function New-Canvas([int]$w, [int]$h) {
  $bmp = New-Object System.Drawing.Bitmap $w, $h, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
  $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAlias
  $g.Clear([System.Drawing.Color]::Transparent)
  return @($bmp, $g)
}
function Get-RoundPath([float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
  $p = New-Object System.Drawing.Drawing2D.GraphicsPath
  $d = $r * 2
  $p.AddArc($x, $y, $d, $d, 180, 90); $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
  $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90); $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
  $p.CloseFigure(); return $p
}
# 把一張圖（可選裁切範圍 $src）縮放畫進圓角格子，左上角放標籤
function Draw-Cell($g, [string]$path, [int]$x, [int]$y, [int]$size, [string]$label, [bool]$fill, $f, $src) {
  $img = [System.Drawing.Image]::FromFile($path)
  if (-not $src) { $src = New-Object System.Drawing.Rectangle 0, 0, $img.Width, $img.Height }
  $rp = Get-RoundPath $x $y $size $size 18
  if ($fill) { $g.FillPath($cellBg, $rp) }
  $g.SetClip($rp)
  $dest = New-Object System.Drawing.Rectangle $x, $y, $size, $size
  $g.DrawImage($img, $dest, $src.X, $src.Y, $src.Width, $src.Height, [System.Drawing.GraphicsUnit]::Pixel, $attr)
  $g.ResetClip()
  if ($label) {
    $m = $g.MeasureString($label, $f)
    $bg = Get-RoundPath ($x + 10) ($y + 8) ($m.Width + 12) ($m.Height + 4) 8
    $g.FillPath($pill, $bg); $bg.Dispose()
    $g.DrawString($label, $f, $ink, ($x + 16), ($y + 10))
  }
  $img.Dispose(); $rp.Dispose()
}
function Save-Canvas($c, [string]$name) {
  $c[1].Dispose(); $p = Join-Path $out $name
  $c[0].Save($p, [System.Drawing.Imaging.ImageFormat]::Png); $c[0].Dispose()
  Write-Host ("輸出 docs\{0}（{1:N0} KB）" -f $name, ((Get-Item $p).Length / 1KB))
}

# hero：待機造型
$c = New-Canvas 640 640
Draw-Cell $c[1] (Join-Path $shots 'idle.png') 0 0 640 '' $false $font $null
Save-Canvas $c 'hero.png'

# expressions：六種狀態 3 x 2
$size = 300; $gap = 14
$cells = @(@('idle', '平常'), @('talking', '說話'), @('happy', '開心'), @('surprised', '驚訝'), @('sad', '難過'), @('sleep', '睡覺'))
$c = New-Canvas (3 * $size + 2 * $gap) (2 * $size + $gap)
for ($i = 0; $i -lt 6; $i++) {
  $col = $i % 3; $row = [math]::Floor($i / 3)
  Draw-Cell $c[1] (Join-Path $shots ($cells[$i][0] + '.png')) ($col * ($size + $gap)) ($row * ($size + $gap)) $size $cells[$i][1] $false $font $null
}
Save-Canvas $c 'expressions.png'

# head-motion：只動頭，裁到上半身看得清楚
$size = 232; $gap = 12
$crop = New-Object System.Drawing.Rectangle 150, 100, 724, 724
$cells = @(@('yaw-l', '轉頭 yaw:-1'), @('yaw-r', '轉頭 yaw:1'), @('pitch-up', '抬頭 pitch:-1'), @('roll', '側傾 roll:9'))
$c = New-Canvas (4 * $size + 3 * $gap) $size
for ($i = 0; $i -lt 4; $i++) {
  Draw-Cell $c[1] (Join-Path $shots ($cells[$i][0] + '.png')) ($i * ($size + $gap)) 0 $size $cells[$i][1] $false $fontS $crop
}
Save-Canvas $c 'head-motion.png'

# layers：前鰭 + 身體 + 頭 = 合成
$size = 220; $gap = 44
$cells = @(
  @((Join-Path $art 'seal-flippers.png'), '前鰭 seal-flippers.png', '+'),
  @((Join-Path $art 'seal-body.png'),     '身體 seal-body.png', '+'),
  @((Join-Path $art 'seal-head.png'),     '頭 seal-head.png', '='),
  @((Join-Path $shots 'idle-alpha.png'),  '合成', ''))
$c = New-Canvas (4 * $size + 3 * $gap) $size
$opFont = New-Object System.Drawing.Font('Microsoft JhengHei UI', 26, [System.Drawing.FontStyle]::Bold)
$opInk  = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 138, 143, 152))
$fmt = New-Object System.Drawing.StringFormat
$fmt.Alignment = [System.Drawing.StringAlignment]::Center; $fmt.LineAlignment = [System.Drawing.StringAlignment]::Center
for ($i = 0; $i -lt 4; $i++) {
  $x = $i * ($size + $gap)
  Draw-Cell $c[1] $cells[$i][0] $x 0 $size $cells[$i][1] $true $fontS $null
  if ($cells[$i][2]) {
    $r = New-Object System.Drawing.RectangleF ($x + $size), 0, $gap, $size
    $c[1].DrawString($cells[$i][2], $opFont, $opInk, $r, $fmt)
  }
}
Save-Canvas $c 'layers.png'

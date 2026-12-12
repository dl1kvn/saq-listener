# Builds the browser version for a web server.
#
#   powershell -ExecutionPolicy Bypass -File web_build\build_web.ps1 [-BaseHref /saq/]
#
# Result: build\web\ (upload its contents to the folder behind BaseHref).
# The page needs HTTPS: browsers allow microphone access only there.
# Everything is served from the own server (no Google CDN for CanvasKit).
param([string]$BaseHref = '/saq/')
$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..')
Set-Location $root

flutter build web --release --base-href $BaseHref --no-web-resources-cdn
if ($LASTEXITCODE -ne 0) { throw 'flutter build web failed' }

# antenna pages (shared with the apps) for the "Connecting an antenna" menu
$docs = Join-Path $root 'build\web\docs'
New-Item -ItemType Directory -Force $docs | Out-Null
Copy-Item (Join-Path $root 'android\app\src\main\assets\docs\*.html') $docs -Force

# CW decoder DeepCW: the wide model (shared with the apps; the browser uses only
# the focus channel) and ONNX Runtime Web. The browser loads them only when the
# decoder is switched on (web/cw_worker.js).
$deepcw = Join-Path $root 'build\web\deepcw'
if (Test-Path $deepcw) { Remove-Item -Recurse -Force $deepcw }
New-Item -ItemType Directory -Force $deepcw | Out-Null
foreach ($f in 'model.onnx', 'LICENSE-DeepCW.txt') {
  Copy-Item (Join-Path $root "android\app\src\main\assets\deepcw\$f") $deepcw -Force
}

# onnxruntime-web from npm, SHA-256 checked, cached in build\ort-web
$ortVersion = '1.20.0'
$ortSha256 = 'eaf09730e8c8c2712dfedbcbdec740979aed90ffe3cf916eb092e333c9f8155f'
$ortCache = Join-Path $root 'build\ort-web'
$ortTgz = Join-Path $ortCache "onnxruntime-web-$ortVersion.tgz"
New-Item -ItemType Directory -Force $ortCache | Out-Null
if (-not (Test-Path $ortTgz) -or (Get-FileHash $ortTgz -Algorithm SHA256).Hash -ne $ortSha256) {
  curl.exe -sSfL -o $ortTgz "https://registry.npmjs.org/onnxruntime-web/-/onnxruntime-web-$ortVersion.tgz"
  if ($LASTEXITCODE -ne 0) { throw 'onnxruntime-web download failed' }
  if ((Get-FileHash $ortTgz -Algorithm SHA256).Hash -ne $ortSha256) { throw 'onnxruntime-web: wrong SHA-256' }
}
$ortX = Join-Path $ortCache 'x'
if (Test-Path $ortX) { Remove-Item -Recurse -Force $ortX }
New-Item -ItemType Directory -Force $ortX | Out-Null
tar.exe -xzf $ortTgz -C $ortX
if ($LASTEXITCODE -ne 0) { throw 'onnxruntime-web: unpacking failed' }
$ortOut = Join-Path $root 'build\web\ort'
New-Item -ItemType Directory -Force $ortOut | Out-Null
foreach ($f in 'ort.wasm.min.js', 'ort-wasm-simd-threaded.mjs', 'ort-wasm-simd-threaded.wasm') {
  Copy-Item (Join-Path $ortX "package\dist\$f") $ortOut -Force
}

# Apache: MIME types older servers do not know (CanvasKit / skwasm, ONNX Runtime)
@"
AddType application/wasm .wasm
AddType text/javascript .mjs
AddType application/octet-stream .onnx
"@ | Set-Content -Encoding ascii (Join-Path $root 'build\web\.htaccess')

$size = (Get-ChildItem build\web -Recurse -File | Measure-Object Length -Sum).Sum / 1MB
Write-Host ("build\web ready ({0:N1} MB), base href {1}" -f $size, $BaseHref)

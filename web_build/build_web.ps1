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

# Apache: MIME types older servers do not know (CanvasKit / skwasm)
@"
AddType application/wasm .wasm
AddType text/javascript .mjs
"@ | Set-Content -Encoding ascii (Join-Path $root 'build\web\.htaccess')

$size = (Get-ChildItem build\web -Recurse -File | Measure-Object Length -Sum).Sum / 1MB
Write-Host ("build\web ready ({0:N1} MB), base href {1}" -f $size, $BaseHref)

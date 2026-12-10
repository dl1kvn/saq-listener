# Builds the Windows release and the setup for GitHub releases.
#
#   powershell -ExecutionPolicy Bypass -File windows\installer\build_installer.ps1
#
# Needs Flutter, Visual Studio 2022 (C++ desktop) and Inno Setup 6.
# Result in build\installer\:
#   saq-listener-<version>-windows-setup.exe   (the release asset)
#   saq-listener-windows-setup.exe             (same file, for a permanent
#                                               releases/latest/download link)
$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..\..')
Set-Location $root

# version from pubspec.yaml (without the build number)
$line = Select-String -Path pubspec.yaml -Pattern '^version:\s*([0-9.]+)' | Select-Object -First 1
if (-not $line) { throw 'No version in pubspec.yaml' }
$version = $line.Matches[0].Groups[1].Value
Write-Host "SAQ Listener $version"

flutter build windows --release
if ($LASTEXITCODE -ne 0) { throw 'flutter build windows failed' }

# Visual C++ runtime (shipped next to the exe)
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
$crt = Get-ChildItem "$vs\VC\Redist\MSVC\*\x64\Microsoft.VC14*.CRT" -Directory |
  Sort-Object FullName -Descending | Select-Object -First 1
if (-not $crt) { throw 'Visual C++ runtime (VC\Redist\MSVC) not found' }

$iscc = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
if (-not (Test-Path $iscc)) { throw 'Inno Setup 6 not found (https://jrsoftware.org/isinfo.php)' }

$out = Join-Path $root 'build\installer'
& $iscc "/DAppVersion=$version" "/DVcRedistDir=$($crt.FullName)" "/DOutputDir=$out" `
  (Join-Path $PSScriptRoot 'saq_listener.iss')
if ($LASTEXITCODE -ne 0) { throw 'Inno Setup failed' }

$setup = Join-Path $out "saq-listener-$version-windows-setup.exe"
Copy-Item $setup (Join-Path $out 'saq-listener-windows-setup.exe') -Force
Get-FileHash $setup -Algorithm SHA256 | Format-List Path, Hash

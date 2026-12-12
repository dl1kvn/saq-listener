# Uploads build\web\ (from build_web.ps1) by FTP.
#
#   powershell -ExecutionPolicy Bypass -File web_build\upload_ftp.ps1 -FtpHost ftp.example.org -User me -RemoteDir /saq
#
# The password comes from $env:SAQ_FTP_PASSWORD or is asked for; it is handed
# to curl in a temporary netrc file, not on the command line. -NoTls allows
# plain FTP for servers without FTPS (the password then travels unencrypted).
param(
  [Parameter(Mandatory = $true)][string]$FtpHost,
  [Parameter(Mandatory = $true)][string]$User,
  [string]$RemoteDir = '/saq',
  [switch]$NoTls
)
$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..')
$web = Join-Path $root 'build\web'
if (-not (Test-Path (Join-Path $web 'index.html'))) { throw 'build\web is missing: run web_build\build_web.ps1 first' }

$password = $env:SAQ_FTP_PASSWORD
if (-not $password) {
  $secure = Read-Host "FTP password for $User@$FtpHost" -AsSecureString
  $password = [Runtime.InteropServices.Marshal]::PtrToStringBSTR(
    [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure))
}
$netrc = [IO.Path]::GetTempFileName()
try {
  Set-Content -Encoding ascii $netrc "machine $FtpHost login $User password $password"
  $tls = if ($NoTls) { @() } else { @('--ssl-reqd') }
  $base = "ftp://$FtpHost/" + $RemoteDir.Trim('/')
  # index.html last, so visitors never get a new page with old files
  $files = Get-ChildItem $web -Recurse -File -Force |
    Sort-Object { $_.Name -eq 'index.html' -and $_.DirectoryName -eq $web }
  $i = 0
  foreach ($f in $files) {
    $i++
    $rel = $f.FullName.Substring($web.Length + 1).Replace('\', '/')
    Write-Host ("[{0}/{1}] {2}" -f $i, $files.Count, $rel)
    & curl.exe --silent --show-error --fail --netrc-file $netrc @tls --ftp-create-dirs `
      -T $f.FullName "$base/$rel"
    if ($LASTEXITCODE -ne 0) { throw "Upload failed: $rel (curl exit $LASTEXITCODE)" }
  }
  Write-Host "Done: $($files.Count) files to $base"
} finally {
  Remove-Item $netrc -Force -ErrorAction SilentlyContinue
}

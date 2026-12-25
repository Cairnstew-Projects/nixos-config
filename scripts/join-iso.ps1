# join-iso.ps1 — download, reassemble, and verify a split NixOS build from GitHub Releases
#
# Usage (PowerShell):
#   iwr "https://github.com/Cairnstew/nixos-config/releases/download/iso-<host>/join-iso.ps1" -OutFile join-iso.ps1; pwsh -File join-iso.ps1 <host>

param([Parameter(Mandatory)][string]$HostName)

$ErrorActionPreference = "Stop"
if ($HostName -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$') {
    Write-Error "Invalid host name: $HostName" -ErrorAction Continue
    exit 2
}

$tag      = "iso-$HostName"
$repo     = "Cairnstew-Projects/nixos-config"
$api      = "https://api.github.com/repos/$repo/releases/tags/$tag"
$prefix   = "https://github.com/$repo/releases/download/$tag/"

# --- Download ---
Write-Host "==> Fetching asset list..."
$urls = (Invoke-RestMethod $api).assets.browser_download_url
if (-not $urls) {
    Write-Error "No release assets found for $tag" -ErrorAction Continue
    exit 1
}
foreach ($url in $urls) {
    if (-not $url.StartsWith($prefix)) {
        Write-Error "Release asset URL outside ${prefix}: $url" -ErrorAction Continue
        exit 1
    }
}

Write-Host "==> Downloading assets in parallel..."
$jobs = $urls | ForEach-Object {
    $url  = $_
    $file = Split-Path $url -Leaf
    Start-Job { Invoke-WebRequest $using:url -OutFile $using:file }
}
$jobs | Wait-Job | Receive-Job

# --- Detect output type ---
$pattern  = "nixos-$HostName.*.sha256"
$checksum = Get-ChildItem $pattern | Select-Object -First 1

if (-not $checksum) {
    Write-Error "No checksum file matching '$pattern' found" -ErrorAction Continue
    exit 1
}

$base = $checksum.Name -replace '\.sha256$', ''

# --- Join ---
Write-Host "==> Locating segments for: $base"
$parts = Get-ChildItem "$base.part*" | Sort-Object Name

if ($parts.Count -eq 0) {
    Write-Error "Error: no files matching '$base.part*' found in $(Get-Location)" -ErrorAction Continue
    exit 1
}

Write-Host "    Found $($parts.Count) segment(s):"
foreach ($part in $parts) {
    $size = "{0:N2} MB" -f ($part.Length / 1MB)
    Write-Host "      $($part.Name)  ($size)"
}

Write-Host ""
Write-Host "==> Joining segments -> $base"
$out = [System.IO.File]::OpenWrite($base)
foreach ($part in $parts) {
    Write-Host "    Adding $($part.Name)..."
    $in = [System.IO.File]::OpenRead($part.FullName)
    $in.CopyTo($out)
    $in.Close()
}
$out.Close()
$size = "{0:N2} GB" -f ((Get-Item $base).Length / 1GB)
Write-Host "    Done. Size: $size"

# --- Verify ---
Write-Host ""
Write-Host "==> Verifying SHA-256 checksum..."
$expected = (Get-Content $checksum.FullName -Raw).Split(" ")[0].Trim()
$actual   = (Get-FileHash $base -Algorithm SHA256).Hash.ToLower()
if ($expected -eq $actual) {
    Write-Host ""
    Write-Host "==> OK - file is intact: $base"
} else {
    Write-Host ""
    Write-Error "ERROR: checksum mismatch!" -ErrorAction Continue
    Remove-Item $base
    exit 1
}

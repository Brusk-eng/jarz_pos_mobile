# Copies the per app+environment web branding over a finished `flutter build web` output and
# rewrites the manifest names / scope and the index.html title. Called by deploy_web.ps1.
param(
    [Parameter(Mandatory = $true)][ValidateSet('pos', 'studio', 'staff')][string]$App,
    [Parameter(Mandatory = $true)][ValidateSet('staging', 'production')][string]$Environment,
    [Parameter(Mandatory = $true)][string]$RepoRoot,
    [Parameter(Mandatory = $true)][string]$BuildDir
)
$ErrorActionPreference = 'Stop'

$brandDir = Join-Path (Join-Path $RepoRoot 'web_branding') "${App}_${Environment}"
if (-not (Test-Path $brandDir)) { throw "Web branding folder not found: $brandDir" }
if (-not (Test-Path $BuildDir)) { throw "Build dir not found: $BuildDir" }

$title = switch ($App) { 'pos' { 'Jarz POS' } 'studio' { 'Jarz Studio' } 'staff' { 'Jarz Staff' } }
if ($Environment -eq 'staging') { $title = "$title STG" }

Copy-Item -Path (Join-Path $brandDir 'favicon.png') -Destination (Join-Path $BuildDir 'favicon.png') -Force
$iconsOut = Join-Path $BuildDir 'icons'
if (-not (Test-Path $iconsOut)) { New-Item -ItemType Directory -Path $iconsOut | Out-Null }
Copy-Item -Path (Join-Path (Join-Path $brandDir 'icons') '*.png') -Destination $iconsOut -Force

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

# manifest.json: names, plus id/start_url/scope/icon paths for the sub-path the app is served from.
$manifestPath = Join-Path $BuildDir 'manifest.json'
$raw = [System.IO.File]::ReadAllText($manifestPath)
$m = $raw | ConvertFrom-Json
$m.name = $title
$m.short_name = $title
if ($App -ne 'pos') {
    $m.id = "/$App/"
    $m.start_url = "/$App/"
    $m.scope = "/$App/"
    foreach ($icon in $m.icons) { $icon.src = $icon.src -replace '^/pos/', "/$App/" }
}
[System.IO.File]::WriteAllText($manifestPath, ($m | ConvertTo-Json -Depth 8), $utf8NoBom)

# index.html: <title> and the iOS home-screen title.
$indexPath = Join-Path $BuildDir 'index.html'
if (Test-Path $indexPath) {
    $html = [System.IO.File]::ReadAllText($indexPath)
    $html = $html -replace '<title>[^<]*</title>', "<title>$title</title>"
    $html = $html -replace '(<meta name="apple-mobile-web-app-title" content=")[^"]*(")', "`${1}$title`${2}"
    [System.IO.File]::WriteAllText($indexPath, $html, $utf8NoBom)
}
Write-Host "[INFO] Web branding applied: $App/$Environment ($title)"

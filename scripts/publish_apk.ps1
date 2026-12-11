<#
.SYNOPSIS
    Publishes a signed Android APK (Jarz POS, Studio or Staff) to the pos-web server so
    internal staff can install it from https://<host>/<app>/download/ without a Firebase
    App Distribution account.

.DESCRIPTION
    Firebase App Distribution stays the primary channel (invite links, in-app update
    notifications). This script is the zero-account fallback: it takes the exact APK that CI
    built and distributed, publishes it next to the Flutter web build, and rebuilds the
    pos-web container so nginx serves it.

    Two server-side details drive the design:
      * pos-web/Dockerfile COPYs web/ into the image, so the container MUST be rebuilt after
        the file lands; dropping the APK on the host alone serves nothing.
      * deploy_web.ps1 wipes web/ before every upload, so the APK cannot live in web/ alone.
        The durable copy lives in /home/ubuntu/pos-web/downloads (POS at its top level,
        Studio in downloads/studio, Staff in downloads/staff). POS is mirrored into
        web/download here and at the end of every POS web deploy; Studio and Staff are copied
        into the image by the Dockerfile straight from the store, so any web deploy keeps them.

    -App picks the app: pos (default, every existing call keeps working), studio or staff.
    Every app has its own Android update floor, raised here after the page verifies: POS in Jarz
    POS Settings, Studio and Staff in their Jarz Mobile App Release row (publish_android_release
    with app=<app>; a backend that predates per-app floors only logs a warning for those two).
    -DryRun resolves the artifact, renders the page and stops before any server contact.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\publish_apk.ps1 -Environment production
    Publishes the newest successful production full_apk build from GitHub Actions.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\publish_apk.ps1 -Environment staging -RunId 32481123362

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\publish_apk.ps1 -App studio -Environment staging

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\publish_apk.ps1 -App staff -Environment production -DryRun -ApkPath C:\tmp\x.apk -Version 1.0.0 -BuildNumber 9 -CommitSha abc1234 -OutDir C:\tmp\preview
#>
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('staging', 'production')]
    [string]$Environment,

    # Which Jarz app to publish. Defaults to pos so existing invocations are unchanged.
    [ValidateSet('pos', 'studio', 'staff')]
    [string]$App = 'pos',

    # Specific Android Release run to publish. Defaults to the newest successful run for
    # this environment that produced an APK artifact.
    [string]$RunId,

    # Publish a local APK instead of a CI artifact (validation builds only).
    [string]$ApkPath,

    [string]$SshKeyPath,
    [switch]$PlanOnly,

    # Resolve the artifact and render the download page locally, then stop: no SSH key is
    # needed, nothing is uploaded, no container is rebuilt, no update floor is touched.
    # The page and its icon land in -OutDir (default: the temp working folder).
    [switch]$DryRun,
    [string]$OutDir,

    # Override the version details otherwise read from the CI metadata artifact. Meant for
    # -ApkPath / -DryRun runs, where there is no metadata to read.
    [string]$Version,
    [string]$BuildNumber,
    [string]$CommitSha,

    # Publish the page WITHOUT making this build mandatory. The default raises the
    # Android update floor to the published build, which is what forces every installed
    # app onto it; pass this only when re-rendering the page must not touch devices.
    [switch]$SkipForceUpdate,

    # Where the floor lives: the Frappe backend container and site on the same host.
    [string]$BackendContainer = 'erp-backend-1',
    [string]$SiteName = 'frontend'
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$workspaceRoot = Split-Path -Parent $repoRoot
if (-not $SshKeyPath) {
    $SshKeyPath = Join-Path $workspaceRoot 'ERPNext-stg.pem'
}

$ghRepo = 'poparab/jarz_pos_mobile'
$remoteRoot = '/home/ubuntu/pos-web'
$remoteDownloadsRoot = "$remoteRoot/downloads"
$remoteWebDir = "$remoteRoot/web"
$remoteServedDir = "$remoteWebDir/download"
# Built up a segment at a time rather than with a 'scripts\pos-web\...' literal: this
# script also runs under pwsh on the Linux CI runner, where a backslash is an ordinary
# filename character and the literal would not resolve. Nested Join-Path because the
# multi-argument form is PowerShell 6+ and this must still run on Windows 5.1.
$posWebDir = Join-Path (Join-Path $repoRoot 'scripts') 'pos-web'
$localPageTemplate = Join-Path $posWebDir 'download-page.html'
$localIconDir = Join-Path $posWebDir 'download-icons'

# Per-app facts. Store: POS keeps its original top-level path; the others get a subdirectory
# beside it, so a publish only ever rewrites (and prunes APKs in) its own app's folder.
# Workflow/ArtifactPrefix: the CI run that builds the app and the artifact names it uploads
# (<prefix>-release-v<version>+<build> for the APK, <prefix>-release-metadata-... for the JSON).
$appConfig = switch ($App) {
    'pos' {
        @{
            Name = 'Jarz POS'; Workflow = 'Android Release'; ArtifactPrefix = $Environment
            StoreDir = $remoteDownloadsRoot; ApkPrefix = 'jarz-pos'
        }
    }
    'studio' {
        @{
            Name = 'Jarz Studio'; Workflow = 'Studio Android Distribution'; ArtifactPrefix = "studio-$Environment"
            StoreDir = "$remoteDownloadsRoot/studio"; ApkPrefix = 'jarz-studio'
        }
    }
    'staff' {
        @{
            Name = 'Jarz Staff'; Workflow = 'Staff Android Distribution'; ArtifactPrefix = "staff-$Environment"
            StoreDir = "$remoteDownloadsRoot/staff"; ApkPrefix = 'jarz-staff'
        }
    }
}
$remoteStoreDir = $appConfig.StoreDir
$artifactApkPattern = "$($appConfig.ArtifactPrefix)-release-v*"
$artifactMetaPattern = "$($appConfig.ArtifactPrefix)-release-metadata-*"

$config = switch ($Environment) {
    'staging' {
        @{
            ServerIp = '13.36.219.136'
            BaseUrl  = 'https://erpstg.orderjarz.com'
            EnvLabel = 'Staging'
        }
    }
    'production' {
        @{
            ServerIp = '13.36.132.13'
            BaseUrl  = 'https://erp.orderjarz.com'
            EnvLabel = 'Production'
        }
    }
}

$apkFileName = "$($appConfig.ApkPrefix)-$Environment-latest.apk"
$downloadUrl = "$($config.BaseUrl)/$App/download/"
$apkUrl = "$downloadUrl$apkFileName"
$sshTarget = "ubuntu@$($config.ServerIp)"

function Write-Info([string]$Message) { Write-Host "[INFO] $Message" -ForegroundColor Green }
function Write-Warn([string]$Message) { Write-Host "[WARN] $Message" -ForegroundColor Yellow }
function Write-Step([string]$Message) { Write-Host "[STEP] $Message" -ForegroundColor Cyan }

function Invoke-Remote {
    param(
        [Parameter(Mandatory = $true)][string]$Command,
        [switch]$IgnoreExitCode
    )

    $output = ssh -q -o StrictHostKeyChecking=no -o ConnectTimeout=10 -i $SshKeyPath $sshTarget $Command 2>&1
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0 -and -not $IgnoreExitCode) {
        throw "Remote command failed ($exitCode): $Command`n$($output -join "`n")"
    }

    return ($output -join "`n").TrimEnd()
}

function Invoke-Scp {
    param(
        [Parameter(Mandatory = $true)][string]$LocalPath,
        [Parameter(Mandatory = $true)][string]$RemotePath
    )

    & scp -o StrictHostKeyChecking=no -i $SshKeyPath $LocalPath "${sshTarget}:$RemotePath" 2>&1 |
        ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -ne 0) {
        throw "Upload failed: $LocalPath -> $RemotePath"
    }
}

function Invoke-Gh {
    param([string[]]$Arguments)

    $output = & gh @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "gh $($Arguments -join ' ') failed ($LASTEXITCODE)`n$($output -join "`n")"
    }

    return ($output -join "`n")
}

function Get-RunArtifacts {
    param([string]$Id)

    $raw = Invoke-Gh -Arguments @(
        'api', "repos/$ghRepo/actions/runs/$Id/artifacts",
        '--jq', '[.artifacts[] | {name, expired, size: .size_in_bytes}]'
    )

    return ($raw | ConvertFrom-Json)
}

# --- Preflight ---------------------------------------------------------------

if (-not $DryRun -and -not (Test-Path $SshKeyPath)) {
    throw "SSH key not found at $SshKeyPath"
}
if (-not (Test-Path $localPageTemplate)) {
    throw "Download page template not found at $localPageTemplate"
}
$localIcon = Join-Path $localIconDir "${App}_$Environment.png"
if (-not (Test-Path $localIcon)) {
    throw "App icon not found at $localIcon"
}

if ($DryRun) {
    Write-Step "DRY RUN: $($appConfig.Name) $($config.EnvLabel) (no server contact)"
}
else {
    Write-Step "Publishing the $($appConfig.Name) $($config.EnvLabel) APK to $($config.ServerIp)"
}
Write-Info "download_page=$downloadUrl"
Write-Info "apk_url=$apkUrl"
Write-Host ''

# --- Resolve the APK ---------------------------------------------------------

$tempDir = Join-Path ([System.IO.Path]::GetTempPath()) "jarz-apk-publish-$App-$Environment"
$metadata = $null
$localApk = $null

if ($ApkPath) {
    if (-not (Test-Path $ApkPath)) {
        throw "APK not found at $ApkPath"
    }
    $localApk = (Resolve-Path $ApkPath).Path
    Write-Warn 'Publishing a local APK; prefer a CI artifact so the served build matches what Firebase distributed.'
    if (-not (Test-Path $tempDir)) { New-Item -ItemType Directory -Path $tempDir -Force | Out-Null }
}
else {
    Write-Step 'Resolving the APK artifact from GitHub Actions...'

    if (-not $RunId) {
        $runsRaw = Invoke-Gh -Arguments @(
            'run', 'list', '--repo', $ghRepo, '--workflow', $appConfig.Workflow,
            '--branch', 'main', '--limit', '40',
            '--json', 'databaseId,displayTitle,conclusion,createdAt'
        )
        $runs = $runsRaw | ConvertFrom-Json |
            Where-Object { $_.conclusion -eq 'success' -and $_.displayTitle -like "* / $Environment / *" }

        foreach ($run in $runs) {
            # A Shorebird patch run reports success but uploads no APK, so the artifact list
            # -- not the run title -- decides which run is publishable.
            $artifacts = Get-RunArtifacts -Id $run.databaseId
            $candidate = $artifacts |
                Where-Object { $_.name -like $artifactApkPattern -and -not $_.expired } |
                Select-Object -First 1
            if ($candidate) {
                $RunId = "$($run.databaseId)"
                Write-Info "run=$RunId ($($run.displayTitle), $($run.createdAt))"
                break
            }
        }

        if (-not $RunId) {
            throw "No successful $App $Environment run in the last 40 carries an unexpired APK artifact. GitHub keeps artifacts for 14 days -- dispatch a fresh full_apk build, or pass -ApkPath."
        }
    }

    $artifacts = Get-RunArtifacts -Id $RunId
    $apkArtifact = $artifacts | Where-Object { $_.name -like $artifactApkPattern } | Select-Object -First 1
    if (-not $apkArtifact) {
        throw "Run $RunId has no $App $Environment APK artifact (Shorebird patch runs do not produce one)."
    }
    if ($apkArtifact.expired) {
        throw "Artifact $($apkArtifact.name) has expired; dispatch a fresh full_apk build."
    }
    $metaArtifact = $artifacts |
        Where-Object { $_.name -like $artifactMetaPattern -and -not $_.expired } |
        Select-Object -First 1

    if (Test-Path $tempDir) { Remove-Item -Recurse -Force $tempDir }
    New-Item -ItemType Directory -Path $tempDir -Force | Out-Null

    Write-Info "artifact=$($apkArtifact.name)"
    $null = Invoke-Gh -Arguments @('run', 'download', $RunId, '--repo', $ghRepo, '-n', $apkArtifact.name, '-D', $tempDir)

    if ($metaArtifact) {
        $null = Invoke-Gh -Arguments @('run', 'download', $RunId, '--repo', $ghRepo, '-n', $metaArtifact.name, '-D', $tempDir)
        $metaFile = Get-ChildItem -Path $tempDir -Filter '*release-metadata.json' -Recurse -File | Select-Object -First 1
        if ($metaFile) {
            $metadata = Get-Content -Path $metaFile.FullName -Raw | ConvertFrom-Json
        }
    }

    $apkFile = Get-ChildItem -Path $tempDir -Filter '*.apk' -Recurse -File | Select-Object -First 1
    if (-not $apkFile) {
        throw "Downloaded artifact $($apkArtifact.name) contained no .apk"
    }
    $localApk = $apkFile.FullName
}

$apkItem = Get-Item $localApk
$localSha = (Get-FileHash $localApk -Algorithm SHA256).Hash.ToLowerInvariant()
$sizeMb = [math]::Round($apkItem.Length / 1MB, 1)

$version = 'unknown'
$buildNumber = 'unknown'
$commit = 'unknown'
if ($metadata) {
    $version = "$($metadata.version)"
    $buildNumber = "$($metadata.build_number)"
    if ($metadata.source -and $metadata.source.short_sha) { $commit = "$($metadata.source.short_sha)" }
    # Studio/Staff metadata carries the APK hash: a mismatch means the wrong file was paired up.
    if ($metadata.sha256 -and "$($metadata.sha256)".ToLowerInvariant() -ne $localSha) {
        throw "APK hash does not match the CI metadata: apk=$localSha metadata=$($metadata.sha256)"
    }
}
elseif ($apkItem.Name -match "$($appConfig.ApkPrefix)-[a-z]+-v(?<version>.+)-(?<sha>[0-9a-f]{7})\.apk") {
    $version = $Matches['version']
    $commit = $Matches['sha']
    if ($version -match '\+(?<build>\d+)$') { $buildNumber = $Matches['build'] }
}

if ($Version) { $version = $Version }
if ($BuildNumber) { $buildNumber = $BuildNumber }
if ($CommitSha) { $commit = $CommitSha }

$publishedAtUtc = (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd HH:mm')

Write-Host ''
Write-Info "apk=$($apkItem.Name)"
Write-Info "version=$version build=$buildNumber commit=$commit"
Write-Info "size=$sizeMb MB sha256=$localSha"
Write-Host ''

if ($PlanOnly) {
    Write-Warn 'PlanOnly: nothing was uploaded.'
    return
}

# --- Render the landing page -------------------------------------------------

Write-Step 'Rendering the download page...'
# -Encoding UTF8 is not optional: Windows PowerShell 5.1 reads a BOM-less file as ANSI,
# which turns the page's Arabic half into mojibake.
$page = Get-Content -Path $localPageTemplate -Raw -Encoding UTF8
$replacements = [ordered]@{
    '{{APP_NAME}}'     = $appConfig.Name
    '{{APP_SLUG}}'     = $App
    '{{ENV_SLUG}}'     = $Environment
    '{{ICON_FILE}}'    = 'icon.png'
    '{{CUR_POS}}'      = $(if ($App -eq 'pos') { ' class="cur"' } else { '' })
    '{{CUR_STUDIO}}'   = $(if ($App -eq 'studio') { ' class="cur"' } else { '' })
    '{{CUR_STAFF}}'    = $(if ($App -eq 'staff') { ' class="cur"' } else { '' })
    '{{CUR_COURIER}}'  = ''
    '{{ENV_LABEL}}'    = "$($config.EnvLabel)"
    '{{VERSION}}'      = $version
    '{{BUILD_NUMBER}}' = $buildNumber
    '{{COMMIT}}'       = $commit
    '{{BUILT_AT}}'     = $publishedAtUtc
    '{{SIZE_MB}}'      = "$sizeMb"
    '{{SHA256}}'       = $localSha
    '{{APK_FILE}}'     = $apkFileName
}
foreach ($key in $replacements.Keys) {
    $page = $page.Replace($key, $replacements[$key])
}
$leftover = [regex]::Matches($page, '\{\{[A-Z_]+\}\}') | ForEach-Object { $_.Value } | Sort-Object -Unique
if ($leftover) {
    throw "Download page still has unfilled placeholders: $($leftover -join ', ')"
}

$localPage = Join-Path $tempDir 'index.html'
# Set-Content -Encoding UTF8 would prepend a BOM on 5.1; write the bytes directly instead.
[System.IO.File]::WriteAllText($localPage, $page, (New-Object System.Text.UTF8Encoding($false)))

$downloadMetadata = [ordered]@{
    app              = $App
    environment      = $Environment
    apk_file         = $apkFileName
    version          = $version
    build_number     = $buildNumber
    commit           = $commit
    sha256           = $localSha
    size_bytes       = $apkItem.Length
    source_run_id    = $RunId
    source_artifact  = $apkItem.Name
    published_at_utc = (Get-Date).ToUniversalTime().ToString('o')
}
$localMeta = Join-Path $tempDir 'download-metadata.json'
# No BOM: Invoke-RestMethod in resolve_prod_patch_base.ps1 returns a BOM-prefixed body as a raw string.
[System.IO.File]::WriteAllText($localMeta, ($downloadMetadata | ConvertTo-Json), (New-Object System.Text.UTF8Encoding($false)))

if ($DryRun) {
    if (-not $OutDir) { $OutDir = Join-Path $tempDir 'dryrun' }
    if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
    $outPage = Join-Path $OutDir "$App-$Environment.html"
    Copy-Item -Path $localPage -Destination $outPage -Force
    Copy-Item -Path $localIcon -Destination (Join-Path $OutDir 'icon.png') -Force
    Write-Warn "DryRun: nothing was uploaded. Page: $outPage (open it next to the icon.png in the same folder; the APK link points at $apkFileName)"
    return
}

# --- Upload ------------------------------------------------------------------

# The Dockerfile must COPY the download store, or a rebuild serves nothing for Studio/Staff.
# Production's Dockerfile is only refreshed by a studio/staff web deploy, so check rather than assume.
if ($App -ne 'pos') {
    $dockerfileHasStore = Invoke-Remote "grep -q 'COPY downloads/' /home/ubuntu/pos-web/Dockerfile && echo yes || echo no"
    if ($dockerfileHasStore -ne 'yes') {
        throw "The pos-web Dockerfile on $($config.ServerIp) does not copy downloads/ yet. Deploy the tracked Dockerfile first (deploy_web.ps1 -App studio or staff, or staging's any web deploy); then re-run."
    }
}

Write-Step 'Uploading to the durable download store...'
$null = Invoke-Remote 'echo ok'
# downloads/ itself must always exist: the Dockerfile COPYs it on every build, whatever the app.
$null = Invoke-Remote "mkdir -p $remoteDownloadsRoot $remoteStoreDir"

# Upload under a temporary name and move it into place, so an interrupted transfer never
# leaves a truncated APK sitting behind a live download link.
Invoke-Scp -LocalPath $localApk -RemotePath "$remoteStoreDir/.upload.apk"
$null = Invoke-Remote "mv -f $remoteStoreDir/.upload.apk $remoteStoreDir/$apkFileName"
Invoke-Scp -LocalPath $localPage -RemotePath "$remoteStoreDir/index.html"
Invoke-Scp -LocalPath $localMeta -RemotePath "$remoteStoreDir/download-metadata.json"
Invoke-Scp -LocalPath $localIcon -RemotePath "$remoteStoreDir/icon.png"

# Drop APKs left by earlier naming schemes so the store holds exactly one build. -maxdepth 1 on
# this app's own folder: publishing Staff can never delete the POS (or Studio) APK.
$null = Invoke-Remote "find $remoteStoreDir -maxdepth 1 -name '*.apk' ! -name '$apkFileName' -delete"

$remoteStoreSha = (Invoke-Remote "sha256sum $remoteStoreDir/$apkFileName | cut -d ' ' -f1").Trim().ToLowerInvariant()
if ($remoteStoreSha -ne $localSha) {
    throw "Uploaded APK hash mismatch: local=$localSha remote=$remoteStoreSha"
}
Write-Info 'upload verified'
Write-Host ''

if ($App -eq 'pos') {
    Write-Step 'Mirroring into the served web directory...'
    # Top-level files only: the studio/ and staff/ subfolders of the store are not POS content.
    $null = Invoke-Remote "mkdir -p $remoteWebDir && rm -rf $remoteServedDir && mkdir -p $remoteServedDir && find $remoteStoreDir -maxdepth 1 -type f -exec cp -a {} $remoteServedDir/ \;"
    Write-Host ''
}
else {
    Write-Info "The Dockerfile copies $remoteStoreDir into /usr/share/nginx/html/$App/download/ during the rebuild."
}

Write-Step 'Rebuilding pos-web container...'
# NOTE: this rebuilds the one shared pos-web container (POS, Studio and Staff web). The other
# apps' web bundles come from web/, studio-web/ and staff-web/ as they stand on the server.
# Required: the Dockerfile COPYs web/ into the image, so a file on the host is not served
# until the image is rebuilt.
# One rebuild at a time per host. The POS, Studio and Staff release workflows and every local
# deploy_web.ps1 run this same rm -f + compose up; two at once delete each other's fresh
# container and leave pos-web DOWN (production, 2026-12-10 23:51 UTC: /pos /studio /staff 404).
# flock on the host serialises every caller, CI or local. A caller waits up to 15 min, then
# fails with exit 75 instead of racing. deploy_web.ps1 takes the same lock file.
$rebuildCommand = "docker ps -aq --filter name=pos-web | xargs -r docker rm -f >/dev/null 2>&1 || true ; cd $remoteRoot && docker compose up -d --build --no-deps pos-web >/dev/null 2>&1 || docker-compose up -d --build --no-deps pos-web >/dev/null 2>&1"
$null = Invoke-Remote "flock -w 900 -E 75 $remoteRoot/.rebuild.lock sh -c '$rebuildCommand'"
Write-Info 'pos-web restarted'
Write-Host ''

# --- Verify ------------------------------------------------------------------

# Windows PowerShell 5.1 can still default to an older protocol on some hosts. Guarded
# because this script also runs under pwsh on the Linux CI runner, where ServicePointManager
# is vestigial -- and $ErrorActionPreference='Stop' would turn a no-op into a failed release.
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }

Write-Step 'Verifying the published download...'
if ($App -eq 'pos') {
    $servedSha = (Invoke-Remote "sha256sum $remoteServedDir/$apkFileName | cut -d ' ' -f1").Trim().ToLowerInvariant()
}
else {
    # Studio/Staff are baked into the image, so read the hash inside the running container.
    $servedSha = (Invoke-Remote "docker exec pos-web sha256sum /usr/share/nginx/html/$App/download/$apkFileName | cut -d ' ' -f1").Trim().ToLowerInvariant()
}
if ($servedSha -ne $localSha) {
    throw "Served APK hash mismatch: local=$localSha served=$servedSha"
}

try {
    $head = Invoke-WebRequest -Uri $apkUrl -Method Head -UseBasicParsing -TimeoutSec 60
    $contentType = "$($head.Headers['Content-Type'])"
    $contentLength = "$($head.Headers['Content-Length'])"
    Write-Info "http_status=$($head.StatusCode) content_type=$contentType content_length=$contentLength"
    if ("$contentLength" -ne "$($apkItem.Length)") {
        Write-Warn "Served Content-Length ($contentLength) does not match the local APK ($($apkItem.Length))."
    }
    if ($contentType -notlike '*android.package-archive*') {
        Write-Warn "Unexpected Content-Type '$contentType'; confirm the nginx download block reached the server (scripts/pos-web/nginx.conf)."
    }
}
catch {
    Write-Warn "Could not verify $apkUrl over HTTPS: $($_.Exception.Message)"
    Write-Warn 'If this is the first publish, run deploy_web.ps1 once so the updated nginx.conf reaches the server.'
}

try {
    $pageHead = Invoke-WebRequest -Uri $downloadUrl -Method Head -UseBasicParsing -TimeoutSec 30
    Write-Info "page_status=$($pageHead.StatusCode)"
}
catch {
    Write-Warn "Could not verify the landing page at $downloadUrl -- $($_.Exception.Message)"
}

try {
    $iconHead = Invoke-WebRequest -Uri "${downloadUrl}icon.png" -Method Head -UseBasicParsing -TimeoutSec 30
    Write-Info "icon_status=$($iconHead.StatusCode)"
}
catch {
    Write-Warn "Could not verify the page icon at ${downloadUrl}icon.png -- $($_.Exception.Message)"
}

# --- Force installed apps onto this build ------------------------------------
#
# Publishing the APK only helps people who go looking for it. What makes an update
# actually land on the tills is the floor in Jarz POS Settings: once it equals this
# build, every older app shows a non-dismissible update screen pointing at this page and
# the backend refuses its API calls (jarz_pos.api.app_release). So the floor follows the
# published build, automatically, on every full APK release.
#
# Runs only AFTER the page is verified to serve this exact APK: raising the floor sends
# every older device here, and a device sent to a download that is not there yet is
# stuck. Shorebird patches never pass through this script (they publish no APK), which
# is why a patch never moves the floor - the patch itself is the update.
#
# bench execute, not HTTP: the raise is deliberately not a whitelisted endpoint, so the
# only way to move the floor is to already hold a shell on that server.
Write-Host ''
#
# Studio and Staff have their own floor too (Jarz Mobile App Release, one row per app): the
# same call with app='<app>', judged against the X-Jarz-App-Build header those apps send.
# It is independent of the POS floor, so raising it never touches the tills.
if ($SkipForceUpdate) {
    Write-Warn 'SkipForceUpdate: the Android update floor was NOT raised. Devices on older builds keep working.'
}
elseif ($buildNumber -notmatch '^\d+$') {
    throw "Cannot raise the update floor: build number resolved to '$buildNumber'. Publish from a CI run (its metadata artifact carries the build number), or pass -SkipForceUpdate if leaving devices alone is intended."
}
else {
    Write-Step "Raising the Android update floor to build $buildNumber..."
    $floorKwargs = if ($App -eq 'pos') {
        "{'build_number': $buildNumber, 'download_url': '$downloadUrl'}"
    }
    else {
        "{'build_number': $buildNumber, 'download_url': '$downloadUrl', 'app': '$App'}"
    }
    # Shipped to the host as base64: PowerShell rewrites the quotes in a native command's
    # arguments (5.1 drops them outright), so a bench --kwargs dict typed inline arrives
    # at the remote shell split into words and bench answers with its usage text. The
    # stderr merge is inside the script so ssh itself stays silent; a native command
    # writing to stderr under $ErrorActionPreference = 'Stop' would throw before the
    # exit code is ever read.
    $floorScript = "docker exec $BackendContainer bench --site $SiteName execute jarz_pos.api.app_release.publish_android_release --kwargs `"$floorKwargs`" 2>&1"
    $floorEncoded = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($floorScript))
    $backendKnowsApps = $true
    try {
        $floorOutput = Invoke-Remote "echo $floorEncoded | base64 -d | bash"
    }
    catch {
        # A backend that predates per-app floors rejects the new `app` argument. That must not
        # fail a Studio/Staff release (the page is already published and verified): those apps
        # are simply ungated until the backend is deployed. POS never passes `app`, so it never
        # lands here, and any other failure is still fatal.
        # Any failure counts here, not only the TypeError: on staging the CI run can leave newer
        # code on the app volume before migrate, so the DocType may simply not exist yet.
        if ($App -ne 'pos') {
            $backendKnowsApps = $false
            Write-Warn "The backend on $($config.EnvLabel) could not raise the $($appConfig.Name) floor (not deployed/migrated with per-app floors yet?). The floor was NOT raised; deploy the backend and re-run this script. Remote said: $(($_.Exception.Message -split "`n" | Select-Object -Last 3) -join ' | ')"
        }
        else {
            throw
        }
    }
    if ($backendKnowsApps) {
        $floorSummary = ($floorOutput -split "`r?`n" | Where-Object { $_ -match 'minimum_build' } | Select-Object -Last 1)
        if ($floorSummary) { Write-Info $floorSummary } elseif ($floorOutput) { Write-Host $floorOutput }

        # Prove it from the outside, the way a device would ask: a build one behind this one
        # must now be told to update, and told that THIS build is the floor.
        Write-Step 'Verifying the update gate over HTTPS...'
        $probeBuild = [int]$buildNumber - 1
        $probeUrl = "$($config.BaseUrl)/api/method/jarz_pos.api.app_release.get_app_requirement?platform=android&build_number=$probeBuild"
        if ($App -ne 'pos') { $probeUrl += "&app=$App" }
        $requirement = $null
        $attempt = 0
        while ($attempt -lt 6) {
            $attempt++
            try {
                $probe = Invoke-RestMethod -Uri $probeUrl -Method Get -UseBasicParsing -TimeoutSec 30
                $requirement = $probe.message
                if ($requirement -and $requirement.update_required -and ([int]$requirement.minimum_build -eq [int]$buildNumber)) { break }
            }
            catch {
                Write-Warn "Gate probe attempt $attempt failed: $($_.Exception.Message)"
            }
            Start-Sleep -Seconds 5
        }
        if (-not $requirement) {
            throw "The update gate could not be read at $probeUrl"
        }
        if ($App -ne 'pos' -and -not $requirement.PSObject.Properties['app']) {
            # An older backend ignores the unknown `app` argument and answers for POS: the reply
            # has no "app" key. Nothing to verify until the backend is deployed.
            Write-Warn "The backend answers without an 'app' key: it predates per-app update floors, so the $($appConfig.Name) gate cannot be verified yet."
        }
        elseif (-not $requirement.update_required -or ([int]$requirement.minimum_build -ne [int]$buildNumber)) {
            throw "The update gate did not take: build $probeBuild reports update_required=$($requirement.update_required) minimum_build=$($requirement.minimum_build), expected minimum_build=$buildNumber. Check Jarz POS Settings > Minimum Android Build on $($config.EnvLabel)."
        }
        else {
            Write-Info "update floor=$($requirement.minimum_build) latest=$($requirement.latest_build) download_url=$($requirement.download_url)"
            Write-Info "Installed apps below build $buildNumber are now forced to update from $downloadUrl"
        }
    }
}

Write-Host ''
Write-Info "Published: $downloadUrl"
Write-Info "Direct APK: $apkUrl"

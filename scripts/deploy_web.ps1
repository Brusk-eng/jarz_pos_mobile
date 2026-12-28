<#
.SYNOPSIS
    Ships the POS / Studio / Staff web apps to the pos-web host by swapping files in place.

.DESCRIPTION
    No Docker image is built and no container is restarted by a normal deploy. pos-web serves
    /home/ubuntu/pos-web/live (bind mount): releases/<app>-<id>/ hold the builds and the symlinks
    live/pos, live/studio, live/staff point at the current ones. A deploy uploads the bundle,
    extracts it to a new release, pre-compresses it and renames the symlink over (atomic; the
    previous 3 releases per app are kept). Layout and shell snippets: scripts/pos-web/pos-web-layout.ps1.

    The first run against a server that still has the old baked-image layout migrates it
    automatically (seeds live/ from web/, studio-web/, staff-web/, installs the new compose file and
    recreates the container ONCE). nginx.conf changes are applied with `nginx -t` + `nginx -s reload`.

    -Rollback points each -App back to its previous kept release (per environment), then probes
    /<app>/. Example: deploy_web.ps1 -Environment production -App pos -Rollback. It needs no clean
    tree and builds nothing; each run steps one release further back, and the next normal deploy
    creates a new release as usual.
#>
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('staging', 'production')]
    [string]$Environment,

    [switch]$PlanOnly,
    # Swap each -App back to its previous release instead of deploying (see .DESCRIPTION).
    [switch]$Rollback,
    [switch]$ForceDeploy,
    [switch]$AllowDirty,
    [string]$SshKeyPath,

    # Which web app to ship. 'pos' (default) is the POS app served at /pos/ and behaves
    # exactly as before. 'studio' builds lib/main_studio.dart with --base-href /studio/
    # and serves it beside the POS app at /studio/ from the same pos-web container (same
    # origin as the API, so the session cookie works). Staging only for now.
    # 'staff' builds lib/main_staff.dart (Jarz Staff) with --base-href /staff/ into
    # pos-web/staff-web. Its version comes from staff_version.txt, never from pubspec.yaml,
    # and a staff deploy touches only staff-web (POS and Studio directories are left alone).
    #
    # Several apps may be given in one run: -App pos,studio,staff (or -App 'pos,studio'; parsed by
    # hand because `powershell -File ... -App a,b` delivers ONE string "a,b" to a [string[]]).
    # Every app is built and uploaded, then each app is swapped in and verified (no container work).
    # A single value behaves exactly as before.
    [string[]]$App = @('pos'),

    # Pin the deploy to a known commit; mirrors deploy_backend.ps1 -Commit so
    # "deploy commit X" means the same thing on both halves of a release.
    # Here it asserts the LOCAL checkout is at that commit, because this script
    # builds the working tree rather than pulling on the server. Several chats
    # share this checkout, so the HEAD you reasoned about and the HEAD that
    # gets stamped into release-metadata.json are not necessarily the same one.
    [string]$Commit,

    # Force the old path: build Flutter web on this PC. By default the build made by the
    # web-prebuild.yml workflow for the pinned commit is downloaded instead, and the local
    # build only runs when no such build can be fetched.
    [switch]$LocalBuild
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$workspaceRoot = Split-Path -Parent $repoRoot
if (-not $SshKeyPath) {
    $SshKeyPath = Join-Path $workspaceRoot 'ERPNext-stg.pem'
}

# The container serves /home/ubuntu/pos-web/live; live/<app> is a symlink to the current release.
# Shared layout helpers (migration, release swap, rollback, nginx reload): scripts/pos-web/.
$localPosWebDir = Join-Path $repoRoot 'scripts\pos-web'
. (Join-Path $localPosWebDir 'pos-web-layout.ps1')
$remoteLiveDir = '/home/ubuntu/pos-web/live'
$remoteWebDir = "$remoteLiveDir/pos"
$legacyWebDir = '/home/ubuntu/pos-web/web'
$remoteMetaPath = "$remoteWebDir/release-metadata.json"
$localNginxConfigPath = Join-Path $localPosWebDir 'nginx.conf'

if (-not (Test-Path $SshKeyPath)) {
    throw "SSH key not found at $SshKeyPath"
}

if (-not (Test-Path $localNginxConfigPath)) {
    throw "POS web nginx config not found at $localNginxConfigPath"
}

$config = switch ($Environment) {
    'staging' {
        @{
            ServerIp = '13.36.219.136'
            PosUrl = 'https://erpstg.orderjarz.com/pos/'
        }
    }
    'production' {
        @{
            ServerIp = '13.36.132.13'
            PosUrl = 'https://erp.orderjarz.com/pos/'
        }
    }
}

$validApps = @('pos', 'studio', 'staff')
$selectedApps = @($App | ForEach-Object { "$_" -split '[,\s]+' } | Where-Object { $_ } | ForEach-Object { $_.ToLowerInvariant() } | Select-Object -Unique)
foreach ($appName in $selectedApps) {
    if ($validApps -notcontains $appName) {
        throw "Unknown app '$appName' in -App. Valid: $($validApps -join ', ')."
    }
}
if ($selectedApps.Count -eq 0) {
    throw '-App selected nothing.'
}
$multiApp = $selectedApps.Count -gt 1

$posBaseUrl = $config.PosUrl

# Points the per-app script variables at one app. Metadata, hash check, upload and health probe
# all work on $remoteWebDir / $config.PosUrl, so switching these reuses them unchanged:
# studio serves from live/studio at /studio/, staff from live/staff at /staff/ (symlinks to releases).
function Set-AppContext([string]$Name) {
    $script:CurrentApp = $Name
    $script:remoteWebDir = "$remoteLiveDir/$Name"
    switch ($Name) {
        'studio' { $script:legacyAppDir = '/home/ubuntu/pos-web/studio-web' }
        'staff'  { $script:legacyAppDir = '/home/ubuntu/pos-web/staff-web' }
        default  { $script:legacyAppDir = $legacyWebDir }
    }
    $script:remoteMetaPath = "$($script:remoteWebDir)/release-metadata.json"
    if ($Name -eq 'pos') {
        $config.PosUrl = $posBaseUrl
    }
    else {
        $config.PosUrl = $posBaseUrl -replace '/pos/$', "/$Name/"
    }
}
Set-AppContext $selectedApps[0]

$sshTarget = "ubuntu@$($config.ServerIp)"

function Write-Info([string]$Message) {
    Write-Host "[INFO] $Message" -ForegroundColor Green
}

function Write-Warn([string]$Message) {
    Write-Host "[WARN] $Message" -ForegroundColor Yellow
}

$script:ScriptStartedAt = [DateTime]::UtcNow
function Write-Step([string]$Message) {
    $now = [DateTime]::UtcNow
    $elapsed = [int][Math]::Round(($now - $script:ScriptStartedAt).TotalSeconds)
    Write-Host "[STEP] $($now.ToString('HH:mm:ss'))Z +$($elapsed)s $Message" -ForegroundColor Cyan
}

function Invoke-Remote {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Command,

        [switch]$IgnoreExitCode
    )

    $output = ssh -n -q -o BatchMode=yes -o StrictHostKeyChecking=no -o ConnectTimeout=10 -o ServerAliveInterval=15 -o ServerAliveCountMax=3 -i $SshKeyPath $sshTarget $Command 2>&1
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0 -and -not $IgnoreExitCode) {
        throw "Remote command failed ($exitCode): $Command`n$($output -join "`n")"
    }

    return ($output -join "`n").TrimEnd()
}

function Invoke-Git {
    param(
        [string[]]$Arguments,
        [switch]$IgnoreExitCode
    )

    $safeDirectory = $repoRoot -replace '\\', '/'
    $output = & git -c "safe.directory=$safeDirectory" -C $repoRoot @Arguments 2>&1
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0 -and -not $IgnoreExitCode) {
        throw "git -C $repoRoot $($Arguments -join ' ') failed ($exitCode)`n$($output -join "`n")"
    }

    return ($output -join "`n").TrimEnd()
}

function Test-WebRuntimeImpact([string[]]$Paths) {
    foreach ($path in $Paths) {
        # Jarz Staff-only files never make the POS (or Studio) web bundle stale.
        if ($CurrentApp -ne 'staff' -and (
            $path -eq 'lib/main_staff.dart' -or
            $path -eq 'staff_version.txt' -or
            $path.StartsWith('lib/src/staff/') -or
            $path.StartsWith('test/staff/'))) {
            continue
        }
        if (
            $path.StartsWith('assets/') -or
            $path.StartsWith('lib/') -or
            $path.StartsWith('tool/') -or
            $path.StartsWith('web/') -or
            $path -eq 'scripts/pos-web/nginx.conf' -or
            $path -eq '.env.prod' -or
            $path -eq '.env.staging' -or
            $path -eq 'l10n.yaml' -or
            $path -eq 'pubspec.yaml' -or
            $path -eq 'pubspec.lock' -or
            $path -eq 'scripts/build_release.bat' -or
            $path -eq 'scripts/build_release.sh'
        ) {
            return $true
        }
    }

    return $false
}

function Get-RepoHead {
    return (Invoke-Git -Arguments @('rev-parse', 'HEAD')).Trim()
}

function Get-DirtyPaths {
    $output = Invoke-Git -Arguments @('status', '--porcelain')
    if ([string]::IsNullOrWhiteSpace($output)) {
        return @()
    }
    return @($output -split "`r?`n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
}

function Get-RemoteReleaseMetadata {
    # Before the one-time migration the metadata still sits in the old per-app directory.
    $raw = Invoke-Remote "if test -f $remoteMetaPath; then cat $remoteMetaPath; elif test -f $legacyAppDir/release-metadata.json; then cat $legacyAppDir/release-metadata.json; fi" -IgnoreExitCode
    if ([string]::IsNullOrWhiteSpace($raw)) {
        return $null
    }

    try {
        return $raw | ConvertFrom-Json
    }
    catch {
        Write-Warn 'Remote web release metadata is not valid JSON; treating web as out of date.'
        return $null
    }
}

function Get-RemoteMainHash {
    return (Invoke-Remote "test -f $remoteWebDir/main.dart.js && sha256sum $remoteWebDir/main.dart.js | cut -d ' ' -f1" -IgnoreExitCode).Trim().ToLowerInvariant()
}

function Test-WebDeployRequired {
    param(
        [Parameter(Mandatory = $true)]
        [string]$LocalHead,

        [Parameter(Mandatory = $true)]
        [string]$LocalNginxConfigHash,

        [Parameter(Mandatory = $false)]
        $RemoteMetadata
    )

    if ($ForceDeploy) {
        return @{
            Required = $true
            Reason = 'force-deploy'
        }
    }

    if (-not $RemoteMetadata -or -not $RemoteMetadata.commit_sha) {
        return @{
            Required = $true
            Reason = 'missing-remote-metadata'
        }
    }

    $remoteNginxConfigHash = "$($RemoteMetadata.pos_web_nginx_conf_sha256)".Trim().ToLowerInvariant()
    if (-not $remoteNginxConfigHash) {
        return @{
            Required = $true
            Reason = 'missing-remote-nginx-config-hash'
        }
    }

    if ($remoteNginxConfigHash -ne $LocalNginxConfigHash) {
        return @{
            Required = $true
            Reason = 'nginx-config-changed'
        }
    }

    $remoteCommit = "$($RemoteMetadata.commit_sha)".Trim()
    if ($remoteCommit -eq $LocalHead -and "$($RemoteMetadata.environment)" -eq $Environment) {
        return @{
            Required = $false
            Reason = 'same-commit-already-deployed'
        }
    }

    $null = Invoke-Git -Arguments @('cat-file', '-e', "$remoteCommit^{commit}") -IgnoreExitCode
    if ($LASTEXITCODE -ne 0) {
        return @{
            Required = $true
            Reason = 'remote-commit-not-present-locally'
        }
    }

    $diffOutput = Invoke-Git -Arguments @('diff', '--name-only', $remoteCommit, $LocalHead)
    $paths = @()
    if (-not [string]::IsNullOrWhiteSpace($diffOutput)) {
        $paths = @($diffOutput -split "`r?`n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    }

    if (-not (Test-WebRuntimeImpact $paths)) {
        return @{
            Required = $false
            Reason = 'no-web-impacting-paths-since-last-web-deploy'
        }
    }

    return @{
        Required = $true
        Reason = 'web-impacting-paths-changed'
    }
}

# Downloads the web-prebuild.yml CI build of one app for the deployed commit. Returns the folder
# holding the finished build (branding applied, like build\web after a local build), or $null with a
# warning when anything is missing; the caller then builds locally.
$prebuildRepo = 'poparab/jarz_pos_mobile'
# Fetches one CI artifact in 16 parallel parts: artifact id from the API, the signed blob URL from the
# redirect of the zip endpoint (never followed with the token, never printed), then pdl.py and
# Expand-Archive. Returns $true on success, $false on any failure (caller falls back to gh).
function Get-PrebuiltArtifactFast([string]$RunId, [string]$ArtifactName, [string]$Dest) {
    try {
        $pdl = Join-Path $HOME '.claude\tools\pdl.py'
        if (-not (Test-Path $pdl)) { return $false }
        # No --jq with embedded quotes: PS 5.1 splits such native arguments. Filter here instead.
        $artifactsJson = & gh api "repos/$prebuildRepo/actions/runs/$RunId/artifacts"
        if ($LASTEXITCODE -ne 0) { return $false }
        $artifactId = (($artifactsJson -join "`n") | ConvertFrom-Json).artifacts | Where-Object { $_.name -eq $ArtifactName } | Select-Object -First 1 -ExpandProperty id
        if (-not $artifactId) { return $false }
        $token = (& gh auth token | Select-Object -First 1)
        if ($LASTEXITCODE -ne 0 -or -not $token) { return $false }
        $signedUrl = $null
        try {
            # PS 5.1 returns the 302 (with a non-terminating error) instead of throwing; newer versions throw.
            $redirect = Invoke-WebRequest -UseBasicParsing -MaximumRedirection 0 -ErrorAction SilentlyContinue -Uri "https://api.github.com/repos/$prebuildRepo/actions/artifacts/$artifactId/zip" -Headers @{ Authorization = "Bearer $token"; 'User-Agent' = 'jarz-deploy' }
            if ($redirect -and $redirect.Headers['Location']) { $signedUrl = "$($redirect.Headers['Location'])" }
        }
        catch {
            if ($_.Exception.Response) { $signedUrl = "$($_.Exception.Response.Headers['Location'])" }
        }
        $token = $null
        if (-not $signedUrl) { return $false }
        $zip = Join-Path (Split-Path -Parent $Dest) "$ArtifactName.zip"
        & python $pdl $signedUrl $zip --parts 16 | Out-Null
        $signedUrl = $null
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path $zip)) { return $false }
        Expand-Archive -Path $zip -DestinationPath $Dest -Force
        Remove-Item -Path $zip -Force -ErrorAction SilentlyContinue
        Write-Info "prebuilt artifact fetched in 16 parts"
        return $true
    }
    catch {
        return $false
    }
}
function Get-PrebuiltWeb([string]$AppName, [string]$Sha, [string]$DestRoot) {
    # PS 5.1 turns native stderr into terminating errors under 'Stop'; exit codes are the signal here.
    $ErrorActionPreference = 'Continue'
    try {
        if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
            Write-Warn 'Prebuilt web: gh CLI not found.'
            return $null
        }
        $runJson = & gh run list --repo $prebuildRepo --workflow web-prebuild.yml --commit $Sha --status success --json databaseId --limit 1
        if ($LASTEXITCODE -ne 0) {
            Write-Warn "Prebuilt web: gh run list failed ($LASTEXITCODE)."
            return $null
        }
        $runs = @(($runJson -join "`n") | ConvertFrom-Json)
        $artifactSha = $Sha
        if ($runs.Count -eq 0 -or -not $runs[0].databaseId) {
            # A scripts/docs-only commit triggers no prebuild. Reuse the newest successful run of an
            # ancestor whose web inputs are identical to $Sha (same paths the workflow triggers on).
            # Not for staff: its build number is the commit count, so an ancestor's build is stale.
            $runs = @()
            if ($AppName -ne 'staff') {
                $recentJson = & gh run list --repo $prebuildRepo --workflow web-prebuild.yml --branch main --status success --json databaseId,headSha --limit 30
                if ($LASTEXITCODE -eq 0) {
                    # Assign first: PowerShell 5.1 emits a JSON array as one object.
                    $recentRuns = ($recentJson -join "`n") | ConvertFrom-Json
                    foreach ($candidate in $recentRuns) {
                        if (-not $candidate.headSha) { continue }
                        & git -C $repoRoot merge-base --is-ancestor $candidate.headSha $Sha 2>$null
                        if ($LASTEXITCODE -ne 0) { continue }
                        & git -C $repoRoot diff --quiet $candidate.headSha $Sha -- lib web web_branding assets tool pubspec.yaml pubspec.lock l10n.yaml .env.staging .env.prod scripts/build_release.sh scripts/build_web_ci.sh scripts/apply_web_branding.ps1 2>$null
                        if ($LASTEXITCODE -eq 0) {
                            $runs = @($candidate)
                            $artifactSha = $candidate.headSha
                            Write-Info "Prebuilt web: reusing ancestor $artifactSha (web inputs identical to $Sha)."
                            break
                        }
                    }
                }
            }
            if ($runs.Count -eq 0) {
                Write-Warn "Prebuilt web: no successful web-prebuild run for $Sha or an ancestor with identical web inputs."
                return $null
            }
        }
        $runId = $runs[0].databaseId
        $artifactName = "web-$AppName-$Environment-$artifactSha"
        $dest = Join-Path $DestRoot "prebuilt-$AppName"
        if (Test-Path $dest) { Remove-Item -Path $dest -Recurse -Force }
        $null = New-Item -ItemType Directory -Path $dest
        # 16-part download first (single-stream gh run download is throttled on this link); the
        # plain gh download stays as the fallback.
        $fastOk = Get-PrebuiltArtifactFast $runId $artifactName $dest
        if (-not $fastOk) {
            if (Test-Path $dest) { Remove-Item -Path $dest -Recurse -Force }
            $null = New-Item -ItemType Directory -Path $dest
            & gh run download $runId --repo $prebuildRepo -n $artifactName -D $dest
        }
        if (-not $fastOk -and $LASTEXITCODE -ne 0) {
            Write-Warn "Prebuilt web: could not download artifact $artifactName from run $runId ($LASTEXITCODE)."
            return $null
        }
        $envAsset = if ($Environment -eq 'production') { 'assets\.env.prod' } else { 'assets\.env.staging' }
        foreach ($required in @('index.html', 'main.dart.js', 'assets\.env', $envAsset)) {
            $file = Join-Path $dest $required
            if (-not (Test-Path $file) -or (Get-Item $file).Length -le 0) {
                Write-Warn "Prebuilt web: $required missing or empty in $artifactName."
                return $null
            }
        }
        Write-Info "prebuilt_run=$runId artifact=$artifactName"
        return $dest
    }
    catch {
        Write-Warn "Prebuilt web: $($_.Exception.Message)"
        return $null
    }
}

Write-Host ''
Write-Info "============================================"
Write-Info "  Deploying Web to $($Environment.ToUpperInvariant())"
Write-Info "============================================"
Write-Host ''

function Test-DeployedWebEnvAssets {
    param(
        [Parameter(Mandatory = $true)][string]$BaseUrl,
        [Parameter(Mandatory = $true)][string]$AppName
    )

    $envFile = if ($Environment -eq 'production') { '.env.prod' } else { '.env.staging' }
    $normalizedBase = if ($BaseUrl.EndsWith('/')) { $BaseUrl } else { "$BaseUrl/" }
    foreach ($assetName in @('.env', $envFile)) {
        $assetUrl = "${normalizedBase}assets/$assetName"
        try {
            $resp = Invoke-WebRequest -UseBasicParsing -Uri $assetUrl -TimeoutSec 30
        }
        catch {
            throw "Deployed web env asset failed [$AppName]: $assetUrl -> $($_.Exception.Message)"
        }
        if ([int]$resp.StatusCode -ne 200 -or -not $resp.Content -or $resp.Content.Length -le 0) {
            throw "Deployed web env asset missing or empty [$AppName]: $assetUrl (status=$($resp.StatusCode), length=$($resp.Content.Length))"
        }
    }
    Write-Info "$AppName env assets HTTP 200 (.env, $envFile)"
}

if ($Rollback) {
    # Swap each app back to its previous kept release. Touches nothing but the live symlinks: no
    # build, no upload, no git state needed (so no -Commit / dirty-tree checks).
    Write-Step "Rolling back web ($($selectedApps -join ', ')) on $Environment..."
    $null = Invoke-Remote 'echo ok'
    foreach ($appName in $selectedApps) {
        Set-AppContext $appName
        $rbOut = Undo-PosWebRelease -SshTarget $sshTarget -SshKeyPath $SshKeyPath -App $appName
        foreach ($outLine in ($rbOut -split "`r?`n")) {
            if ($outLine -match '^rolled_back_') { Write-Info "$appName $outLine" }
        }
        $rbMeta = Get-RemoteReleaseMetadata
        if ($rbMeta) { Write-Info "$appName now serves commit $($rbMeta.commit_sha)" }
        $rbResponse = Invoke-WebRequest -UseBasicParsing -Uri $config.PosUrl -TimeoutSec 30
        Write-Info "$appName HTTP status: $($rbResponse.StatusCode)"
        Test-DeployedWebEnvAssets -BaseUrl $config.PosUrl -AppName $appName
    }
    Write-Host ''
    exit 0
}

$localHead = Get-RepoHead

# Enforce -Commit before the dirty check and before any build, so a mismatch
# costs nothing. Prefix-matched: callers quote the short SHA git log shows them.
if ($Commit) {
    $wantedCommit = $Commit.Trim().ToLowerInvariant()
    if ($wantedCommit -notmatch '^[0-9a-f]{7,40}$') {
        throw "-Commit must be a hex git SHA of 7-40 characters; got '$Commit'."
    }
    if (-not $localHead.ToLowerInvariant().StartsWith($wantedCommit)) {
        throw (
            "COMMIT PIN MISMATCH: -Commit $wantedCommit but this checkout is at $localHead.`n`n" +
            "Another chat has moved HEAD in this shared checkout, so the build would ship " +
            "code you have not reviewed, stamped with a commit you did not intend. Nothing " +
            "has been built or uploaded.`n`n" +
            "Confirm what is checked out (git log --oneline -1), then re-run with that SHA."
        )
    }
    Write-Info "-Commit $wantedCommit confirmed: local HEAD is $localHead"
}

# The build below compiles the WORKING TREE, but release-metadata.json is stamped
# with $localHead. Several Claude chats share this checkout, so a dirty tree means
# shipping another chat's half-finished code under a commit SHA that does not
# contain it - an artifact no one can trace back to a commit. Refuse by default.
$dirtyPaths = Get-DirtyPaths
if ($dirtyPaths.Count -gt 0) {
    $listing = ($dirtyPaths | Select-Object -First 20) -join "`n  "
    $summary = "Working tree is dirty ($($dirtyPaths.Count) path(s)):`n  $listing"
    if ($PlanOnly) {
        Write-Warn $summary
        Write-Warn 'Plan only - no artifact is produced, continuing.'
    }
    elseif ($AllowDirty) {
        Write-Warn $summary
        Write-Warn "-AllowDirty set: shipping the working tree even though release-metadata.json will report $localHead."
    }
    else {
        throw ("$summary`n`nRefusing to deploy: the web build compiles the working tree but stamps " +
            "commit $localHead, so uncommitted work would ship under a commit that does not " +
            "contain it. Commit your paths (git commit -m '...' -- <paths>) and re-run, or pass " +
            "-AllowDirty to override.")
    }
}

Write-Step "Checking web host $($config.ServerIp)..."
$null = Invoke-Remote 'echo ok'
Write-Info 'SSH connected'
Write-Host ''

# One-time migration to the bind-mount layout, automatic and idempotent: a server that already has it
# costs one ssh round trip. Skipped for -PlanOnly (a plan never changes the server; the metadata
# reads below fall back to the legacy directories).
if (-not $PlanOnly) {
    Initialize-PosWebLiveLayout -SshTarget $sshTarget -SshKeyPath $SshKeyPath -Environment $Environment -PosWebDir $localPosWebDir
    Write-Host ''
}

$localNginxConfigHash = (Get-FileHash $localNginxConfigPath -Algorithm SHA256).Hash.ToLowerInvariant()

# One deploy decision per app (each app has its own remote release-metadata.json).
$remoteMetadataByApp = @{}
$webDecisionByApp = @{}
foreach ($appName in $selectedApps) {
    Set-AppContext $appName
    $remoteMetadataByApp[$appName] = Get-RemoteReleaseMetadata
    $webDecisionByApp[$appName] = Test-WebDeployRequired -LocalHead $localHead -LocalNginxConfigHash $localNginxConfigHash -RemoteMetadata $remoteMetadataByApp[$appName]
}
$appsToDeploy = @($selectedApps | Where-Object { $webDecisionByApp[$_].Required })

if ($PlanOnly) {
    Write-Step 'Web deploy plan'
    Write-Info "local_head=$localHead"
    Write-Info "local_pos_web_nginx_conf_sha256=$localNginxConfigHash"
    foreach ($appName in $selectedApps) {
        $remoteMetadata = $remoteMetadataByApp[$appName]
        if ($multiApp) { Write-Info "app=$appName" }
        if ($remoteMetadata) {
            Write-Info "remote_web_commit=$($remoteMetadata.commit_sha)"
            Write-Info "remote_web_environment=$($remoteMetadata.environment)"
            Write-Info "remote_pos_web_nginx_conf_sha256=$($remoteMetadata.pos_web_nginx_conf_sha256)"
        }
        else {
            Write-Info 'remote_web_commit=unknown'
        }
        Write-Info "web_reason=$($webDecisionByApp[$appName].Reason)"
        if ($multiApp) {
            Write-Output "WEB_DEPLOY_REQUIRED_$($appName.ToUpperInvariant())=$($webDecisionByApp[$appName].Required.ToString().ToLowerInvariant())"
        }
    }
    # Overall flag (what release_router.ps1 reads): true when any selected app needs a deploy.
    Write-Output "WEB_DEPLOY_REQUIRED=$(($appsToDeploy.Count -gt 0).ToString().ToLowerInvariant())"
    exit 0
}

if ($appsToDeploy.Count -eq 0) {
    foreach ($appName in $selectedApps) {
        $prefix = if ($multiApp) { "$appName`: " } else { '' }
        Write-Info "Skipping web deploy: $prefix$($webDecisionByApp[$appName].Reason)"
    }
    Write-Host ''
    exit 0
}
if ($multiApp) {
    foreach ($appName in $selectedApps) {
        if ($appsToDeploy -notcontains $appName) {
            Write-Info "Skipping $appName`: $($webDecisionByApp[$appName].Reason)"
        }
    }
    Write-Info "Deploying apps: $($appsToDeploy -join ', ')"
}

# ---------------------------------------------------------------------------------------------
# Phase 1+2: build and pack every app, then upload them all. Builds run first, so a build failure
# in app N never leaves apps 1..N-1 swapped live while the rest of the release is missing.
# ---------------------------------------------------------------------------------------------
$tarExe = Join-Path $env:SystemRoot 'System32\tar.exe'
if (-not (Test-Path $tarExe)) {
    throw "tar.exe not found at $tarExe (ships with Windows 10+)."
}
$packDir = Join-Path ([System.IO.Path]::GetTempPath()) ("jarz-web-" + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $packDir
$built = [ordered]@{}

try {
    foreach ($appName in $appsToDeploy) {
        Set-AppContext $appName
        if ($multiApp) {
            Write-Host ''
            Write-Info "---------- $appName ----------"
        }

$usedPrebuilt = $false
if ($LocalBuild) {
    Write-Info 'Prebuilt web skipped: -LocalBuild.'
}
else {
    Write-Step "Fetching prebuilt web ($CurrentApp, $Environment) for $localHead..."
    $prebuiltDir = Get-PrebuiltWeb $CurrentApp $localHead $packDir
    if ($prebuiltDir) {
        $buildWebDir = Join-Path $repoRoot 'build\web'
        if (Test-Path $buildWebDir) { Remove-Item -Path $buildWebDir -Recurse -Force }
        $null = New-Item -ItemType Directory -Path $buildWebDir -Force
        Copy-Item -Path (Join-Path $prebuiltDir '*') -Destination $buildWebDir -Recurse -Force
        $usedPrebuilt = $true
        Write-Step "Using CI prebuilt web for $CurrentApp (local build skipped)."
        Write-Host ''
    }
    else {
        Write-Warn "No usable prebuilt for $CurrentApp; falling back to the local build."
    }
}

Write-Step 'Resolving Sentry release id...'
# Web builds shipped without SENTRY_RELEASE, so every web event landed in Sentry as
# the pubspec default "jarz_pos@1.0.0+1" — indistinguishable across builds and
# impossible to tie an error back to a commit. Reuse the same release_metadata tool
# the Android workflow uses so web and Android share one release scheme
# (e.g. staging-v1.0.0+327-c994c5f). build_release.bat forwards these as
# --dart-define when they are present in the environment.
$staffVersion = ''
if ($CurrentApp -eq 'staff') {
    # Staff owns its version: staff_version.txt, not pubspec.yaml (POS-owned). The build number is the
    # commit count, a counter of its own that no POS or Studio release moves.
    $staffVersionPath = Join-Path $repoRoot 'staff_version.txt'
    if (-not (Test-Path $staffVersionPath)) { throw "staff_version.txt not found at $staffVersionPath" }
    $staffVersion = (Get-Content -Path $staffVersionPath -TotalCount 1).Trim()
    if ($staffVersion -notmatch '^\d+\.\d+\.\d+$') { throw "staff_version.txt must hold x.y.z, got '$staffVersion'" }
    $staffBuild = (Invoke-Git -Arguments @('rev-list', '--count', 'HEAD')).Trim()
    $releaseMetaRaw = @("RELEASE_ID=staff-$Environment-v$staffVersion+$staffBuild-$($localHead.Substring(0,7))", "BUILD_NUMBER=$staffBuild")
}
Push-Location $repoRoot
try {
    if ($CurrentApp -ne 'staff' -and -not $usedPrebuilt) {
    $releaseMetaRaw = & dart run tool/release_metadata.dart --channel $Environment 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to resolve release metadata:`n$($releaseMetaRaw -join "`n")"
    }
    }
}
finally {
    Pop-Location
}

$sentryRelease = ''
$sentryDist = ''
foreach ($line in $releaseMetaRaw) {
    if ("$line" -match '^RELEASE_ID=(.+)$') { $sentryRelease = $Matches[1].Trim() }
    elseif ("$line" -match '^BUILD_NUMBER=(.+)$') { $sentryDist = $Matches[1].Trim() }
}
if (-not $sentryRelease -and -not $usedPrebuilt) {
    throw "Could not parse RELEASE_ID from release metadata output:`n$($releaseMetaRaw -join "`n")"
}

$env:SENTRY_RELEASE = $sentryRelease
$env:SENTRY_DIST = $sentryDist
Write-Info "sentry_release=$sentryRelease"
Write-Info "sentry_dist=$sentryDist"

if (-not $usedPrebuilt) {
Write-Step 'Building Flutter web release (local build)...'
$buildStdoutPath = [System.IO.Path]::GetTempFileName()
$buildStderrPath = [System.IO.Path]::GetTempFileName()
try {
    $buildCommand = """$repoRoot\scripts\build_release.bat"" $Environment web"
    if ($CurrentApp -eq 'studio') {
        # The Studio app reads the POS env file and logs in against the Frappe site.
        # Same names build_release.bat uses: production builds with ENV=prod and the .env.prod file.
        $studioEnvDefine = if ($Environment -eq 'production') { 'prod' } else { $Environment }
        $buildCommand = "flutter build web --release -t lib/main_studio.dart --base-href /studio/ --dart-define=ENV=$studioEnvDefine --dart-define=SENTRY_ENVIRONMENT=$Environment --dart-define=SENTRY_RELEASE=$sentryRelease --dart-define=SENTRY_DIST=$sentryDist --dart-define-from-file=.env.$studioEnvDefine"
    }
    if ($CurrentApp -eq 'staff') {
        $staffEnvDefine = if ($Environment -eq 'production') { 'prod' } else { $Environment }
        $buildCommand = "flutter build web --release -t lib/main_staff.dart --base-href /staff/ --build-name=$staffVersion --build-number=$sentryDist --dart-define=ENV=$staffEnvDefine --dart-define=STAFF_VERSION=$staffVersion --dart-define=SENTRY_ENVIRONMENT=$Environment --dart-define=SENTRY_RELEASE=$sentryRelease --dart-define=SENTRY_DIST=$sentryDist --dart-define-from-file=.env.$staffEnvDefine"
    }
    $buildProcess = Start-Process -FilePath 'cmd.exe' `
        -ArgumentList '/c', $buildCommand `
        -WorkingDirectory $repoRoot `
        -NoNewWindow `
        -Wait `
        -PassThru `
        -RedirectStandardOutput $buildStdoutPath `
        -RedirectStandardError $buildStderrPath

    $buildOutput = @()
    if (Test-Path $buildStdoutPath) {
        $buildOutput += Get-Content -Path $buildStdoutPath
    }
    if (Test-Path $buildStderrPath) {
        $buildOutput += Get-Content -Path $buildStderrPath
    }

    if ($buildProcess.ExitCode -ne 0) {
        throw "Flutter web build failed ($($buildProcess.ExitCode))`n$($buildOutput -join "`n")"
    }

    if ($buildOutput) {
        $buildOutput | ForEach-Object { Write-Host $_ }
    }
}
finally {
    Remove-Item -Path $buildStdoutPath, $buildStderrPath -ErrorAction SilentlyContinue
}
Write-Host ''

# Per app+environment web branding (favicon, PWA icons, manifest names). web/ holds the POS
# production defaults; web_branding/<app>_<env>/ overrides them in the build output.
Write-Step 'Applying web branding...'
& (Join-Path $PSScriptRoot 'apply_web_branding.ps1') -App $CurrentApp -Environment $Environment -RepoRoot $repoRoot -BuildDir (Join-Path $repoRoot 'build\web')
Write-Host ''

}

$localMainPath = Join-Path $repoRoot 'build\web\main.dart.js'
if (-not (Test-Path $localMainPath)) {
    throw "Web build output not found at $localMainPath"
}

$localHash = (Get-FileHash $localMainPath -Algorithm SHA256).Hash.ToLowerInvariant()
$releaseMetadata = [ordered]@{
    commit_sha = $localHead
    environment = $Environment
    generated_at_utc = (Get-Date).ToUniversalTime().ToString('o')
    main_dart_js_sha256 = $localHash
    pos_web_nginx_conf_sha256 = $localNginxConfigHash
}
if ($CurrentApp -eq 'staff') {
    $releaseMetadata['app'] = 'staff'
    $releaseMetadata['staff_version'] = $staffVersion
    $releaseMetadata['staff_build'] = $sentryDist
}
$localMetaPath = Join-Path $repoRoot 'build\web\release-metadata.json'
$releaseMetadata | ConvertTo-Json | Set-Content -Path $localMetaPath -Encoding UTF8

# Pack the finished bundle NOW: the next app's build overwrites build\web. Flutter's output has no
# pre-compressed files, so a .tar.gz shrinks the single-stream upload (this link is throttled per
# stream) from ~47 MB to ~16 MB. The server still gzip -9's each file for nginx gzip_static below.
Write-Step 'Packing web bundle (tar.gz)...'
$localTarPath = Join-Path $packDir "$CurrentApp.tar.gz"
& $tarExe -czf $localTarPath -C (Join-Path $repoRoot 'build\web') .
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $localTarPath)) {
    throw "tar.exe failed to pack build\web ($LASTEXITCODE)"
}
Write-Info ("packed {0}: {1:N1} MB" -f $CurrentApp, ((Get-Item $localTarPath).Length / 1MB))
Write-Host ''

        $built[$appName] = @{
            Name = $appName
            LocalTar = $localTarPath
            LocalHash = $localHash
            RemoteWebDir = $remoteWebDir
            Url = $config.PosUrl
        }
    }

    Write-Step 'Uploading web bundle(s) to server...'
    # One scp per app, all at the same time (each is its own stream). Extraction happens below into a
    # staging dir beside the live one; the live dir is only replaced by a rename, so it is never
    # empty or half-written while the upload runs.
    $uploads = @()
    foreach ($appName in $built.Keys) {
        $remoteTar = "/home/ubuntu/.web-upload-$appName.tar.gz"
        $built[$appName].RemoteTar = $remoteTar
        $scpArgs = @('-o', 'BatchMode=yes', '-o', 'StrictHostKeyChecking=no', '-o', 'ConnectTimeout=15', '-o', 'ServerAliveInterval=15', '-o', 'ServerAliveCountMax=3', '-i', "`"$SshKeyPath`"", "`"$($built[$appName].LocalTar)`"", "${sshTarget}:$remoteTar")
        $scpProcess = Start-Process -FilePath 'scp' -ArgumentList $scpArgs -NoNewWindow -PassThru
        $null = $scpProcess.Handle   # cache the handle so ExitCode is readable after WaitForExit
        $uploads += [pscustomobject]@{
            App = $appName
            Process = $scpProcess
        }
        Start-Sleep -Milliseconds 700
    }
    foreach ($upload in $uploads) {
        $upload.Process.WaitForExit()
    }
    foreach ($upload in $uploads) {
        if ($upload.Process.ExitCode -ne 0) {
            throw "Web bundle upload failed for $($upload.App) (scp exit $($upload.Process.ExitCode))"
        }
    }
    Write-Host ''
}
finally {
    Remove-Item -Path $packDir -Recurse -Force -ErrorAction SilentlyContinue
}

# nginx.conf first (reload only, no rebuild): the config is in the conf.d bind mount.
Write-Step 'Applying POS web server config (nginx -t + reload if changed)...'
Update-PosWebNginxConf -SshTarget $sshTarget -SshKeyPath $SshKeyPath -LocalConfPath $localNginxConfigPath
Write-Host ''

foreach ($appName in $built.Keys) {
    Set-AppContext $appName
    if ($multiApp) { Write-Info "---------- $appName ----------" }
    $item = $built[$appName]

    Write-Step 'Extracting bundle into a new release and swapping the live symlink...'
    # The remote script (scripts/pos-web/pos-web-layout.ps1) extracts into live/releases/<app>-<id>,
    # links download/ into the APK store, pre-compresses for gzip_static (main.dart.js goes out as
    # ~3.0 MB instead of 3.7 MB, fonts ~400 KB instead of 830 KB), and only then renames the app's
    # symlink over the old one. The container is not touched; the previous 3 releases stay for -Rollback.
    $extractOutput = Publish-PosWebRelease -SshTarget $sshTarget -SshKeyPath $SshKeyPath -App $appName -RemoteTar $item.RemoteTar -ShortSha $localHead.Substring(0, 7)
    foreach ($outLine in ($extractOutput -split "`r?`n")) {
        if ($outLine -match '^(precompressed_files|release)=') { Write-Info $outLine }
    }
    Write-Host ''
}
Set-AppContext $selectedApps[0]

Write-Step 'Verifying deployed web artifact...'
# Poll for the artifact, do not trust one read.
#
# The HTTP probe below already learned this lesson; the HASH read had not, and
# on 2026-08-26 it threw 'Could not read remote main.dart.js hash' on a
# production deploy that was entirely correct — the file appeared moments later
# and matched the local build byte for byte (7,233,494 bytes, same sha256).
# Between the scp and this read sit a `docker rm -f` and a `compose up --build`
# that recreate the container over the same directory, so a read landing in
# that gap sees nothing.
#
# (With the swap-only layout there is no container restart any more, so both reads normally
# pass at once; the polls stay as a cheap guard.)
#
# The failure mode this prevents is worse than a slow deploy: a green deploy
# reported as a failure invites someone to "recover" a production POS that was
# never broken.
foreach ($appName in $built.Keys) {
    Set-AppContext $appName
    $localHash = $built[$appName].LocalHash
    if ($multiApp) { Write-Info "---------- verify $appName ----------" }

    $remoteHash = $null
    $hashDeadline = (Get-Date).AddSeconds(60)
    do {
        $remoteHash = Get-RemoteMainHash
        if ($remoteHash) { break }
        Start-Sleep -Seconds 3
    } while ((Get-Date) -lt $hashDeadline)

    if (-not $remoteHash) {
        throw "Could not read remote main.dart.js hash after web deploy (polled 60s) [$appName]"
    }
    if ($remoteHash -ne $localHash) {
        throw "Remote web hash mismatch [$appName]. local=$localHash remote=$remoteHash"
    }
    # The first probe can land right after a one-time layout migration while
    # nginx is still coming up and 404 on a deploy that is already correct — the
    # byte-for-byte hash check above has passed by this point. That false failure
    # has aborted a production deploy mid-chain, so poll instead of trusting one
    # request. A genuinely broken deploy still fails, just 60s later.
    $httpResponse = $null
    $probeDeadline = (Get-Date).AddSeconds(60)
    $probeError = $null
    do {
        try {
            $httpResponse = Invoke-WebRequest -UseBasicParsing -Uri $config.PosUrl -TimeoutSec 30
        } catch {
            $probeError = $_
            if ((Get-Date) -lt $probeDeadline) {
                Write-Warn "POS web not answering yet; retrying..."
                Start-Sleep -Seconds 5
            }
        }
    } while (-not $httpResponse -and (Get-Date) -lt $probeDeadline)

    if (-not $httpResponse) {
        throw "POS web did not answer at $($config.PosUrl) within 60s after the swap: $probeError"
    }
    Write-Info "Local main.dart.js hash: $localHash"
    Write-Info "Remote main.dart.js hash: $remoteHash"
    Write-Info "POS web HTTP status: $($httpResponse.StatusCode)"
    Test-DeployedWebEnvAssets -BaseUrl $config.PosUrl -AppName $appName
    Write-Host ''
}

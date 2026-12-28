# Smart release router.
#
#   -Environment staging | production   one leg, exactly as before.
#   -Environment both                   ONE-APPROVAL release (owner decision 2026-12-13):
#       staging release -> staging gate -> production release, in one run, same pins and options.
#       Staging is an automatic rehearsal: nobody checks it by hand. The gate runs
#       server-config/verify_remote.ps1 -Environment staging plus an HTTP smoke
#       (/api/method/ping returns pong, /pos/ returns 200). If any staging step or the gate
#       fails the run stops with "staging gate failed - production NOT deployed" and exits non-zero.
#       Each leg is a child run of this script, so production-only behaviour (studio / staff /
#       courier dispatch) still happens only in the production leg.
#       With -PlanOnly, 'both' prints the staging plan then the production plan and stops;
#       that combined plan is what the owner approves.
#
# Timing: every real run appends one JSON line per phase to
# <workspace>\.scratch\release-timing\releases.jsonl (release id, environment, phase, UTC start/end,
# seconds, result, commit pins). Logging never fails a release.
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('staging', 'production', 'both')]
    [string]$Environment,

    [switch]$PlanOnly,
    [switch]$AllowDirtyWorkingTree,
    [switch]$IncludeFirebase,
    [ValidateSet('auto', 'full_apk', 'shorebird_patch', 'none')]
    [string]$MobileReleaseType = 'auto',
    # Backward-compatible Flutter/Android commit alias. Backend and Flutter
    # repositories have independent histories, so never reuse this for backend.
    [string]$CommitSha,
    [string]$BackendCommitSha,
    # Pin for jarz_social (separate repo, separate history). Opts jarz_social into the
    # backend deploy; see -SocialCommit in deploy_backend.ps1.
    [string]$SocialCommitSha,
    [string]$FlutterCommitSha,
    [string]$ReleaseNotes,
    # Which apps this run releases. pos = backend + POS web + POS Android exactly as before.
    # studio / staff / courier = their own Android workflows, dispatched for production only
    # (on staging they release by themselves on every push to main). Comma separated, e.g.
    # -Apps pos,studio. Default: all four. Parsed by hand because `powershell -File ... -Apps a,b`
    # delivers one string "a,b" to a [string[]] parameter.
    [string[]]$Apps = @('pos', 'studio', 'staff', 'courier'),
    [int]$FirebaseTimeoutMinutes = 45,
    [int]$FirebasePollSeconds = 10,
    [int]$FirebaseRunDiscoveryGraceSeconds = 60,
    [string]$BackendRepoPath,
    [string]$WooRepoPath,
    [switch]$SkipWeb,
    # Forwarded to deploy_backend.ps1 on the production leg: reuse a backup taken by
    # `deploy_backend.ps1 -BackupOnly` if its marker is younger than this many minutes.
    # `-Environment both` sets it by itself (45) when its overlapped backup succeeded.
    [int]$UseRecentBackupMinutes = 0
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$workspaceRoot = Split-Path -Parent $repoRoot
$erpRoot = Split-Path -Parent $workspaceRoot
if (-not $BackendRepoPath) {
    $BackendRepoPath = Join-Path $erpRoot 'frappe_docker\development\frappe-bench\apps\jarz_pos'
}
if (-not $WooRepoPath) {
    $WooRepoPath = Join-Path $erpRoot 'frappe_docker\development\frappe-bench\apps\jarz_woocommerce_integration'
}

$backendScriptPath = Join-Path $PSScriptRoot 'deploy_backend.ps1'
$webScriptPath = Join-Path $PSScriptRoot 'deploy_web.ps1'
$androidReleaseScriptPath = Join-Path $PSScriptRoot 'watch_android_release.ps1'
$mobileClassifierPath = Join-Path $PSScriptRoot 'classify_mobile_release.ps1'

function Test-SameCommit([string]$Left, [string]$Right) {
    if (-not $Left -or -not $Right) {
        return $false
    }

    $leftValue = $Left.Trim().ToLowerInvariant()
    $rightValue = $Right.Trim().ToLowerInvariant()
    return $leftValue.StartsWith($rightValue) -or $rightValue.StartsWith($leftValue)
}

if ($CommitSha -and $FlutterCommitSha -and -not (Test-SameCommit $CommitSha $FlutterCommitSha)) {
    throw "-CommitSha is the legacy Flutter/Android alias and conflicts with -FlutterCommitSha. Supply one Flutter commit value."
}
$effectiveFlutterCommitSha = if ($FlutterCommitSha) { $FlutterCommitSha } else { $CommitSha }

function Resolve-PinToFullSha {
    # Every pin is resolved to its full 40-char SHA up front, in the repo it belongs to.
    # Short SHAs broke the 2026-12-15 release twice: the Android watcher compares strings
    # against the full origin head, and deploy_backend's -Commit gave COMMIT PIN MISMATCH.
    # Fetches origin only when the SHA is not known locally yet. Throws on an unknown or
    # ambiguous prefix, so a bad pin stops the run before anything is deployed.
    param([string]$Pin, [string]$RepositoryPath, [string]$Label)
    if (-not $Pin) { return $Pin }
    $value = $Pin.Trim().ToLowerInvariant()
    if ($value -notmatch '^[0-9a-f]{7,40}$') {
        throw "$Label pin must be a hex git SHA of 7-40 characters; got '$Pin'."
    }
    if (-not (Test-Path $RepositoryPath)) {
        throw "$Label pin '$Pin' cannot be resolved: repo not found at $RepositoryPath"
    }
    $safeDirectory = $RepositoryPath -replace '\\', '/'
    $resolved = $null
    foreach ($attempt in 1..2) {
        $previousEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            $out = & git -c "safe.directory=$safeDirectory" -C $RepositoryPath rev-parse --verify --quiet "$value^{commit}" 2>$null
        }
        finally { $ErrorActionPreference = $previousEap }
        if ($LASTEXITCODE -eq 0 -and $out) { $resolved = ([string]$out).Trim().ToLowerInvariant(); break }
        if ($attempt -eq 1) {
            $previousEap = $ErrorActionPreference
            $ErrorActionPreference = 'Continue'
            try { & git -c "safe.directory=$safeDirectory" -c http.version=HTTP/1.1 -C $RepositoryPath fetch --quiet origin 2>$null | Out-Null }
            finally { $ErrorActionPreference = $previousEap }
        }
    }
    if (-not $resolved -or $resolved -notmatch '^[0-9a-f]{40}$') {
        throw "$Label pin '$Pin' does not resolve to exactly one commit in $RepositoryPath (unknown or ambiguous prefix, even after git fetch). Pass the full 40-char SHA."
    }
    if ($resolved -ne $value) {
        Write-Host "[INFO] $Label pin $value resolved to $resolved" -ForegroundColor Green
    }
    return $resolved
}

$socialRepoPath = Join-Path (Split-Path -Parent $BackendRepoPath) 'jarz_social'
$BackendCommitSha = Resolve-PinToFullSha -Pin $BackendCommitSha -RepositoryPath $BackendRepoPath -Label 'Backend (jarz_pos)'
$SocialCommitSha = Resolve-PinToFullSha -Pin $SocialCommitSha -RepositoryPath $socialRepoPath -Label 'Social (jarz_social)'
$effectiveFlutterCommitSha = Resolve-PinToFullSha -Pin $effectiveFlutterCommitSha -RepositoryPath $repoRoot -Label 'Flutter (jarz_pos_mobile)'
# Hand the full SHAs to the per-environment legs of a -Environment both run too
# (Invoke-ReleaseLeg rebuilds their arguments from $PSBoundParameters).
if ($PSBoundParameters.ContainsKey('BackendCommitSha')) { $PSBoundParameters['BackendCommitSha'] = $BackendCommitSha }
if ($PSBoundParameters.ContainsKey('SocialCommitSha')) { $PSBoundParameters['SocialCommitSha'] = $SocialCommitSha }
if ($PSBoundParameters.ContainsKey('FlutterCommitSha')) { $PSBoundParameters['FlutterCommitSha'] = $effectiveFlutterCommitSha }
if ($PSBoundParameters.ContainsKey('CommitSha')) { $PSBoundParameters['CommitSha'] = $effectiveFlutterCommitSha }

function Write-Info([string]$Message) {
    Write-Host "[INFO] $Message" -ForegroundColor Green
}

function Write-Warn([string]$Message) {
    Write-Host "[WARN] $Message" -ForegroundColor Yellow
}

function Write-Step([string]$Message) {
    Write-Host "[STEP] $Message" -ForegroundColor Cyan
}

function Test-CommandAvailable([string]$CommandName) {
    if (-not (Get-Command $CommandName -ErrorAction SilentlyContinue)) {
        throw "$CommandName is required but was not found in PATH"
    }
}

function Invoke-GitText {
    param(
        [Parameter(Mandatory = $true)]
        [string]$RepositoryPath,

        [Parameter(Mandatory = $true)]
        [string[]]$Arguments,

        [switch]$IgnoreExitCode
    )

    $previousNativeErrorPreference = $PSNativeCommandUseErrorActionPreference
    $PSNativeCommandUseErrorActionPreference = $false
    $safeDirectory = $RepositoryPath -replace '\\', '/'
    try {
        $output = & git -c "safe.directory=$safeDirectory" -c http.version=HTTP/1.1 -C $RepositoryPath @Arguments 2>&1
    }
    finally {
        $PSNativeCommandUseErrorActionPreference = $previousNativeErrorPreference
    }

    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0 -and -not $IgnoreExitCode) {
        throw "git -C $RepositoryPath $($Arguments -join ' ') failed ($exitCode)`n$($output -join "`n")"
    }

    return ($output -join "`n").TrimEnd()
}

function Get-RepoStatus {
    param(
        [Parameter(Mandatory = $true)]
        [string]$RepositoryPath,

        [Parameter(Mandatory = $true)]
        [string]$Label
    )

    if (-not (Test-Path $RepositoryPath)) {
        return @{
            Label = $Label
            RepositoryPath = $RepositoryPath
            Exists = $false
            Dirty = $false
            Paths = @()
        }
    }

    $statusOutput = Invoke-GitText -RepositoryPath $RepositoryPath -Arguments @('status', '--porcelain')
    $paths = @()
    if (-not [string]::IsNullOrWhiteSpace($statusOutput)) {
        $paths = @(
            $statusOutput -split "`r?`n" |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
            ForEach-Object {
                $line = $_
                if ($line.Length -gt 3) {
                    $pathPart = $line.Substring(3)
                    if ($pathPart -match ' -> ') {
                        $pathPart = ($pathPart -split ' -> ')[1]
                    }
                    $pathPart.Trim()
                }
            }
        )
    }

    return @{
        Label = $Label
        RepositoryPath = $RepositoryPath
        Exists = $true
        Dirty = $paths.Count -gt 0
        Paths = $paths
    }
}

function Test-MobileRuntimeImpact([string[]]$Paths) {
    foreach ($path in $Paths) {
        if (
            $path.StartsWith('android/') -or
            $path.StartsWith('assets/') -or
            $path.StartsWith('lib/') -or
            $path -eq '.env.prod' -or
            $path -eq '.env.staging' -or
            $path -eq 'l10n.yaml' -or
            $path -eq 'pubspec.yaml' -or
            $path -eq 'pubspec.lock' -or
            $path -eq 'shorebird.yaml' -or
            $path -eq 'scripts/build_release.bat' -or
            $path -eq 'scripts/build_release.sh' -or
            $path -eq 'tool/release_metadata.dart'
        ) {
            return $true
        }
    }

    return $false
}

function Test-WebRuntimeImpact([string[]]$Paths) {
    foreach ($path in $Paths) {
        # Jarz Staff-only files never make the POS web bundle stale (staff releases on its own).
        if ($path -eq 'lib/main_staff.dart' -or $path -eq 'staff_version.txt' -or
            $path.StartsWith('lib/src/staff/') -or $path.StartsWith('test/staff/')) { continue }
        if (
            $path.StartsWith('assets/') -or
            $path.StartsWith('lib/') -or
            $path.StartsWith('web/') -or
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

function Test-BackendRuntimeImpact([string[]]$Paths) {
    foreach ($path in $Paths) {
        if (
            $path.StartsWith('.github/') -or
            $path.StartsWith('documentation/') -or
            $path.StartsWith('docs/') -or
            $path.StartsWith('jarz_pos/tests/') -or
            $path -match '(^|/)README(\.|$)'
        ) {
            continue
        }

        return $true
    }

    return $false
}

function Invoke-PowerShellScript {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ScriptPath,

        [Parameter(Mandatory = $true)]
        [string[]]$Arguments
    )

    $output = & powershell -NoProfile -ExecutionPolicy Bypass -File $ScriptPath @Arguments 2>&1
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
        throw "powershell -File $ScriptPath $($Arguments -join ' ') failed ($exitCode)`n$($output -join "`n")"
    }

    return ($output -join "`n").TrimEnd()
}

function Get-KeyValueFromText {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Text,

        [Parameter(Mandatory = $true)]
        [string]$Key
    )

    $pattern = "(?m)^$([regex]::Escape($Key))=(.*)$"
    $match = [regex]::Match($Text, $pattern)
    if (-not $match.Success) {
        return $null
    }

    return $match.Groups[1].Value.Trim()
}

function Invoke-MobileClassifier {
    $output = & $mobileClassifierPath -RepoPath $repoRoot -Format Env 2>&1
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
        throw "$mobileClassifierPath failed ($exitCode)`n$($output -join "`n")"
    }

    $map = @{}
    foreach ($line in ($output -join "`n") -split "`r?`n") {
        if ($line -match '^(?<key>[A-Z0-9_]+)=(?<value>.*)$') {
            $map[$Matches['key']] = $Matches['value']
        }
    }

    return $map
}

$validApps = @('pos', 'studio', 'staff', 'courier')
$selectedApps = @($Apps | ForEach-Object { $_ -split '[,\s]+' } | Where-Object { $_ } | ForEach-Object { $_.ToLowerInvariant() } | Select-Object -Unique)
foreach ($appName in $selectedApps) {
    if ($validApps -notcontains $appName) {
        throw "Unknown app '$appName' in -Apps. Valid: $($validApps -join ', ')."
    }
}
if ($selectedApps.Count -eq 0) {
    throw '-Apps selected nothing.'
}
$includePos = $selectedApps -contains 'pos'

# ---- Timing log ------------------------------------------------------------------------------
# One release id per run; the children of a 'both' run inherit it through the environment.
if (-not $env:JARZ_RELEASE_ID) {
    $env:JARZ_RELEASE_ID = (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmss') + '-' + [Guid]::NewGuid().ToString('N').Substring(0, 6)
}
$releaseId = $env:JARZ_RELEASE_ID
$timingLogPath = Join-Path $erpRoot '.scratch\release-timing\releases.jsonl'
$releasePins = [ordered]@{
    backend = $BackendCommitSha
    flutter = $effectiveFlutterCommitSha
    social  = $SocialCommitSha
}

function Write-ReleaseTiming {
    param(
        [string]$Env,
        [string]$Phase,
        [DateTime]$StartedUtc,
        [string]$Result
    )
    try {
        $endedUtc = [DateTime]::UtcNow
        $record = [ordered]@{
            release_id  = $releaseId
            environment = $Env
            phase       = $Phase
            start_utc   = $StartedUtc.ToString('yyyy-MM-ddTHH:mm:ssZ')
            end_utc     = $endedUtc.ToString('yyyy-MM-ddTHH:mm:ssZ')
            seconds     = [int][Math]::Round(($endedUtc - $StartedUtc).TotalSeconds)
            result      = $Result
            pins        = $releasePins
        }
        $line = ($record | ConvertTo-Json -Compress -Depth 4)
        $dir = Split-Path -Parent $timingLogPath
        if (-not (Test-Path $dir)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        }
        [System.IO.File]::AppendAllText($timingLogPath, $line + "`n", (New-Object System.Text.UTF8Encoding($false)))
    }
    catch {
        Write-Warn "Timing log write failed (ignored): $($_.Exception.Message)"
    }
}

# ---- Staging gate (used between the legs of -Environment both) ---------------------------------
function Invoke-HttpSmoke {
    param(
        [Parameter(Mandatory = $true)][string]$Url,
        [string]$MustContain,
        [switch]$RequireNonEmpty
    )
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
    $lastError = ''
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            $response = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 20
            if ([int]$response.StatusCode -eq 200) {
                $body = [string]$response.Content
                if ($RequireNonEmpty -and [string]::IsNullOrEmpty($body)) {
                    $lastError = '200 but body is empty'
                }
                elseif (-not $MustContain -or $body -match [regex]::Escape($MustContain)) {
                    return $null
                }
                else {
                    $lastError = "200 but body lacks '$MustContain'"
                }
            }
            else {
                $lastError = "status $($response.StatusCode)"
            }
        }
        catch {
            $lastError = $_.Exception.Message
        }
        if ($attempt -lt 3) { Start-Sleep -Seconds 5 }
    }
    return "$Url -> $lastError"
}

function Invoke-StagingGate {
    $stagingBase = 'https://erpstg.orderjarz.com'
    $failures = @()

    Write-Step 'Staging gate: verify_remote.ps1 -Environment staging'
    $verifyScript = Join-Path $workspaceRoot 'server-config\verify_remote.ps1'
    if (-not (Test-Path $verifyScript)) {
        $failures += "verify_remote.ps1 not found at $verifyScript"
    }
    else {
        & powershell -NoProfile -ExecutionPolicy Bypass -File $verifyScript -Environment staging | Out-Host
        if ($LASTEXITCODE -ne 0) {
            $failures += "verify_remote.ps1 exited $LASTEXITCODE"
        }
    }

    Write-Step 'Staging gate: HTTP smoke (ping, web entrypoints & .env assets)'
    $pingFailure = Invoke-HttpSmoke -Url "$stagingBase/api/method/ping" -MustContain 'pong'
    if ($pingFailure) { $failures += $pingFailure }
    $posFailure = Invoke-HttpSmoke -Url "$stagingBase/pos/" -RequireNonEmpty
    if ($posFailure) { $failures += $posFailure }
    foreach ($assetName in @('.env', '.env.staging')) {
        $assetFailure = Invoke-HttpSmoke -Url "$stagingBase/pos/assets/$assetName" -RequireNonEmpty
        if ($assetFailure) { $failures += $assetFailure }
    }
    foreach ($webApp in @('studio', 'staff')) {
        if ($selectedApps -contains $webApp) {
            $appFailure = Invoke-HttpSmoke -Url "$stagingBase/$webApp/" -RequireNonEmpty
            if ($appFailure) { $failures += $appFailure }
            foreach ($assetName in @('.env', '.env.staging')) {
                $appAssetFailure = Invoke-HttpSmoke -Url "$stagingBase/$webApp/assets/$assetName" -RequireNonEmpty
                if ($appAssetFailure) { $failures += $appAssetFailure }
            }
        }
    }

    if ($failures.Count -gt 0) {
        foreach ($failure in $failures) { Write-Warn "gate: $failure" }
        return $false
    }
    Write-Info 'Staging gate passed.'
    return $true
}

function Invoke-ReleaseLeg([string]$TargetEnvironment, [string[]]$ExtraArgs = @()) {
    # Re-run this script for one environment with the caller's own parameters.
    # $ExtraArgs (e.g. '-UseRecentBackupMinutes','45') are appended and win over a same-named bound parameter.
    $legArgs = @('-Environment', $TargetEnvironment)
    foreach ($key in $script:BoundParameters.Keys) {
        if ($key -eq 'Environment') { continue }
        if ($ExtraArgs -contains "-$key") { continue }
        $value = $script:BoundParameters[$key]
        if ($value -is [System.Management.Automation.SwitchParameter]) {
            if ($value.IsPresent) { $legArgs += "-$key" }
        }
        elseif ($value -is [array]) {
            $legArgs += @("-$key", ($value -join ','))
        }
        else {
            $legArgs += @("-$key", [string]$value)
        }
    }
    $legArgs += $ExtraArgs
    & powershell -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath @legArgs | Out-Host
    return $LASTEXITCODE
}

$script:BoundParameters = $PSBoundParameters

if ($Environment -eq 'both') {
    Write-Host ''
    Write-Info "One-approval release $releaseId : staging -> staging gate -> production"
    $bothStart = [DateTime]::UtcNow

    if ($PlanOnly) {
        foreach ($leg in @('staging', 'production')) {
            Write-Step "Plan: $leg"
            $planExit = Invoke-ReleaseLeg $leg
            if ($planExit -ne 0) { throw "Plan for $leg failed (exit $planExit)." }
        }
        Write-Info 'Plan only: nothing was deployed. Approving this plan approves the full staging -> gate -> production run.'
        exit 0
    }

    # Overlap the production pre-deploy backup with the staging leg. It is the same backup the production
    # deploy would take (deploy_backend.ps1 -BackupOnly), just started ~10-20 min earlier; the production
    # leg reuses it only if it is still younger than $backupReuseMinutes minutes. Any failure here is
    # logged and the production leg simply takes its own backup, so this can never fail the release.
    $backupReuseMinutes = 45
    $backupProc = $null
    $backupStart = [DateTime]::UtcNow
    $backupLog = Join-Path (Split-Path -Parent $timingLogPath) "$releaseId-production-backup.log"
    if ($includePos) {
        try {
            $backupDir = Split-Path -Parent $timingLogPath
            if (-not (Test-Path $backupDir)) { New-Item -ItemType Directory -Path $backupDir -Force | Out-Null }
            Write-Step 'Starting the production backup in the background (overlaps the staging leg)...'
            $backupProc = Start-Process -FilePath 'powershell' -PassThru -NoNewWindow `
                -RedirectStandardOutput $backupLog -RedirectStandardError "$backupLog.err" `
                -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$backendScriptPath`"", '-Environment', 'production', '-BackupOnly')
            $null = $backupProc.Handle   # cache the handle so ExitCode is readable after WaitForExit
            Write-Info "Background backup log: $backupLog"
        }
        catch {
            Write-Warn "Could not start the background production backup (the production leg will take its own): $($_.Exception.Message)"
            $backupProc = $null
        }
    }
    else {
        Write-Info 'pos is not in -Apps, so no backend deploy: no overlapped production backup.'
    }

    $legStart = [DateTime]::UtcNow
    $stagingExit = Invoke-ReleaseLeg 'staging'
    if ($stagingExit -ne 0) {
        Write-ReleaseTiming -Env 'both' -Phase 'staging_release_failed' -StartedUtc $legStart -Result 'failed'
        Write-Host '[ERROR] staging release failed - production NOT deployed' -ForegroundColor Red
        exit 1
    }

    $legStart = [DateTime]::UtcNow
    $gateOk = Invoke-StagingGate
    Write-ReleaseTiming -Env 'staging' -Phase 'staging_gate' -StartedUtc $legStart -Result $(if ($gateOk) { 'ok' } else { 'failed' })
    if (-not $gateOk) {
        Write-Host '[ERROR] staging gate failed - production NOT deployed' -ForegroundColor Red
        exit 1
    }

    $productionExtraArgs = @()
    if ($backupProc) {
        $backupResult = 'failed'
        try {
            if (-not $backupProc.WaitForExit(30 * 60 * 1000)) {
                Write-Warn 'Background production backup still running after 30 min; abandoning it (the production leg will take its own).'
                try { $backupProc.Kill() } catch { }
                $backupResult = 'timeout'
            }
            elseif ($backupProc.ExitCode -eq 0) {
                $backupResult = 'ok'
            }
        }
        catch {
            Write-Warn "Waiting for the background backup failed: $($_.Exception.Message)"
        }
        Write-ReleaseTiming -Env 'production' -Phase 'production_backup_overlap' -StartedUtc $backupStart -Result $backupResult
        if ($backupResult -eq 'ok') {
            Write-Info "Background production backup finished OK; the production leg will reuse it (<= $backupReuseMinutes min old)."
            $productionExtraArgs = @('-UseRecentBackupMinutes', "$backupReuseMinutes")
        }
        else {
            Write-Warn "Background production backup $backupResult (see $backupLog); the production leg will take its own backup."
        }
    }

    $productionExit = Invoke-ReleaseLeg 'production' $productionExtraArgs
    if ($productionExit -ne 0) {
        Write-ReleaseTiming -Env 'both' -Phase 'total' -StartedUtc $bothStart -Result 'failed'
        Write-Host '[ERROR] production release failed (staging already deployed and passed its gate)' -ForegroundColor Red
        exit 1
    }
    Write-ReleaseTiming -Env 'both' -Phase 'total' -StartedUtc $bothStart -Result 'ok'
    Write-Host ''
    Write-Info 'One-approval release completed: staging, gate and production all passed.'
    exit 0
}

# Single-environment run: time the whole leg (real runs only; -PlanOnly is not logged).
$legPhaseName = "$($Environment)_release"
$legStartedUtc = [DateTime]::UtcNow
trap {
    if ($legStartedUtc -and -not $PlanOnly -and $Environment -ne 'both') {
        Write-ReleaseTiming -Env $Environment -Phase $legPhaseName -StartedUtc $legStartedUtc -Result 'failed'
    }
    throw $_
}

# The non-POS Android apps. Studio and Staff live in this repo and release through their own
# workflows (file names are fixed: run_number is the build number); Courier is a separate repo.
# On staging each releases by itself on every push to main, so only production is dispatched.
$extraAppWorkflows = [ordered]@{
    studio  = @{ Repo = 'poparab/jarz_pos_mobile';     Workflow = 'studio-android-distribution.yml' }
    staff   = @{ Repo = 'poparab/jarz_pos_mobile';     Workflow = 'staff-android-distribution.yml'  }
    courier = @{ Repo = 'poparab/jarz_courier_mobile'; Workflow = 'firebase-app-distribution.yml'  }
}

function Get-ExtraAppDispatchArgs([string]$AppName) {
    $spec = $extraAppWorkflows[$AppName]
    $dispatchArgs = @('workflow', 'run', $spec.Workflow, '--repo', $spec.Repo, '--ref', 'main', '-f', 'environment=production')
    # Only forward a release type somebody chose on purpose; 'auto' is every workflow's default.
    # (Courier's workflow is being given the same inputs; omit the flag unless it is needed.)
    if ($MobileReleaseType -in @('full_apk', 'shorebird_patch')) {
        $dispatchArgs += @('-f', "release_type=$($MobileReleaseType)")
    }
    if ($ReleaseNotes) {
        $dispatchArgs += @('-f', "release_notes=$ReleaseNotes")
    }
    return $dispatchArgs
}

Test-CommandAvailable 'git'
Test-CommandAvailable 'powershell'

foreach ($requiredPath in @($backendScriptPath, $webScriptPath, $androidReleaseScriptPath, $mobileClassifierPath, $repoRoot)) {
    if (-not (Test-Path $requiredPath)) {
        throw "Required path not found: $requiredPath"
    }
}

$mobileStatus = Get-RepoStatus -RepositoryPath $repoRoot -Label 'mobile'
$backendStatus = Get-RepoStatus -RepositoryPath $BackendRepoPath -Label 'backend'
$wooStatus = Get-RepoStatus -RepositoryPath $WooRepoPath -Label 'woo'

$mobileRuntimeDirty = Test-MobileRuntimeImpact $mobileStatus.Paths
$webRuntimeDirty = Test-WebRuntimeImpact $mobileStatus.Paths
$backendRuntimeDirty = (Test-BackendRuntimeImpact $backendStatus.Paths) -or (Test-BackendRuntimeImpact $wooStatus.Paths)
$anyDirty = $mobileStatus.Dirty -or $backendStatus.Dirty -or $wooStatus.Dirty
$mobileClassification = Invoke-MobileClassifier
$classifiedMobileType = $mobileClassification['MOBILE_RELEASE_TYPE']
$classifiedMobileReason = $mobileClassification['MOBILE_RELEASE_REASON']
$effectiveMobileType = switch ($MobileReleaseType) {
    'auto' { $classifiedMobileType }
    'full_apk' { 'full_apk' }
    'shorebird_patch' { 'shorebird_patch' }
    'none' { 'none' }
}

Write-Host ''
Write-Info "Smart release router: $Environment"
Write-Host ''

Write-Step 'Local repo safety check'
foreach ($status in @($mobileStatus, $backendStatus, $wooStatus)) {
    if (-not $status.Exists) {
        Write-Warn "$($status.Label): repo not found at $($status.RepositoryPath)"
        continue
    }

    $state = if ($status.Dirty) { 'dirty' } else { 'clean' }
    Write-Info "$($status.Label): $state"
    foreach ($path in $status.Paths | Select-Object -First 8) {
        Write-Host "        $path"
    }
}
Write-Host ''

if ($PlanOnly) {
    Write-Step 'Plan summary'
    Write-Info "mobile_runtime_changes=$($mobileRuntimeDirty.ToString().ToLowerInvariant())"
    Write-Info "mobile_release_type=$effectiveMobileType"
    Write-Info "mobile_release_reason=$classifiedMobileReason"
    Write-Info "web_runtime_changes=$($webRuntimeDirty.ToString().ToLowerInvariant())"
    Write-Info "backend_runtime_changes=$($backendRuntimeDirty.ToString().ToLowerInvariant())"
    Write-Info "release_blocked_by_dirty_worktree=$($anyDirty.ToString().ToLowerInvariant())"
    if ($effectiveMobileType -eq 'shorebird_patch') {
        Write-Info 'Android mobile release would use a Shorebird patch after devices have the Shorebird-enabled APK installed.'
    }
    elseif ($effectiveMobileType -eq 'full_apk') {
        Write-Info 'Android mobile release would use a full APK release path.'
    }
    elseif ($mobileRuntimeDirty) {
        Write-Info 'Android mobile release still requires explicit review.'
    }
    if ($webRuntimeDirty) {
        Write-Info 'Flutter web deploy would be relevant once changes are committed and pushed to GitHub.'
    }
    if ($backendRuntimeDirty) {
        Write-Info 'Backend deploy would be relevant once backend changes are committed and pushed to GitHub.'
    }
    if (-not $mobileRuntimeDirty -and -not $webRuntimeDirty -and -not $backendRuntimeDirty) {
        Write-Info 'No runtime-impacting local changes detected.'
    }
    Write-Info "apps=$($selectedApps -join ',')"
    if (-not $includePos) {
        Write-Info 'pos not selected: backend, POS web and POS Android are skipped.'
    }
    foreach ($appName in @($extraAppWorkflows.Keys | Where-Object { $selectedApps -contains $_ })) {
        if ($Environment -eq 'production') {
            Write-Info "$appName would be dispatched: gh $((Get-ExtraAppDispatchArgs $appName) -join ' ')"
        }
        else {
            Write-Info "$appName releases to staging by itself on every push to main; nothing to dispatch."
        }
    }
    Write-Host ''
    exit 0
}

if ($anyDirty -and -not $AllowDirtyWorkingTree) {
    throw 'Smart release router refused to execute because one or more repos have uncommitted changes. Commit and push first, or use -PlanOnly to inspect the plan safely.'
}

$backendDeployRequired = $false
if ($includePos) {
    $backendPlanArgs = @('-Environment', $Environment, '-PlanOnly')
    if ($BackendCommitSha) {
        $backendPlanArgs += @('-Commit', $BackendCommitSha)
    }
    if ($SocialCommitSha) {
        $backendPlanArgs += @('-SocialCommit', $SocialCommitSha)
    }
    $backendPlanOutput = Invoke-PowerShellScript -ScriptPath $backendScriptPath -Arguments $backendPlanArgs
    $backendDeployRequired = (Get-KeyValueFromText -Text $backendPlanOutput -Key 'DEPLOY_REQUIRED') -eq 'true'
}
$webDeployRequired = $false
if ($includePos -and -not $SkipWeb) {
    $webPlanArgs = @('-Environment', $Environment, '-PlanOnly')
    if ($effectiveFlutterCommitSha) {
        $webPlanArgs += @('-Commit', $effectiveFlutterCommitSha)
    }
    $webPlanOutput = Invoke-PowerShellScript -ScriptPath $webScriptPath -Arguments $webPlanArgs
    $webDeployRequired = (Get-KeyValueFromText -Text $webPlanOutput -Key 'WEB_DEPLOY_REQUIRED') -eq 'true'
}

$androidReleaseShouldRun = $false
if (-not $includePos) {
    # POS not selected: no POS Android release either.
}
elseif ($Environment -eq 'staging' -and $effectiveMobileType -ne 'none') {
    $androidReleaseShouldRun = $true
}
elseif ($IncludeFirebase -and $effectiveMobileType -ne 'none') {
    $androidReleaseShouldRun = $true
}

Write-Step 'Execution plan'
Write-Info "backend_deploy_required=$($backendDeployRequired.ToString().ToLowerInvariant())"
Write-Info "web_deploy_required=$($webDeployRequired.ToString().ToLowerInvariant())"
Write-Info "mobile_release_type=$effectiveMobileType"
Write-Info "android_release_action=$(if ($androidReleaseShouldRun) { 'watch-or-trigger' } else { 'skip' })"
Write-Host ''

$androidReleaseError = $null
$releaseJobs = @()
if ($backendDeployRequired) {
    Write-Step 'Starting backend deploy in parallel...'
    $releaseJobs += Start-Job -Name 'backend-release' -ArgumentList $backendScriptPath, $Environment, $BackendCommitSha, $SocialCommitSha, $UseRecentBackupMinutes -ScriptBlock {
        param($scriptPath, $targetEnvironment, $targetCommit, $socialCommit, $recentBackupMinutes)
        # -Yes on every leg: this job has no console, so deploy_backend's PRODUCTION prompt reads
        # EOF and cancels. The one approval for the release was given before the router ran.
        $arguments = @('-Environment', $targetEnvironment, '-Yes')
        if ($targetEnvironment -eq 'production' -and $recentBackupMinutes -gt 0) {
            $arguments += @('-UseRecentBackupMinutes', "$recentBackupMinutes")
        }
        if ($targetCommit) {
            $arguments += @('-Commit', $targetCommit)
        }
        if ($socialCommit) {
            $arguments += @('-SocialCommit', $socialCommit)
        }
        & powershell -NoProfile -ExecutionPolicy Bypass -File $scriptPath @arguments 2>&1
        if ($LASTEXITCODE -ne 0) {
            throw "Backend deploy failed with exit code $LASTEXITCODE"
        }
    }
}
else {
    Write-Info 'Skipping backend deploy; target server is already on the latest backend commits.'
}

if ($webDeployRequired) {
    Write-Step 'Starting Flutter web deploy in parallel...'
    $releaseJobs += Start-Job -Name 'web-release' -ArgumentList $webScriptPath, $Environment, $effectiveFlutterCommitSha, ([bool]$AllowDirtyWorkingTree) -ScriptBlock {
        param($scriptPath, $targetEnvironment, $targetCommit, $allowDirty)
        $arguments = @('-Environment', $targetEnvironment)
        if ($targetCommit) {
            $arguments += @('-Commit', $targetCommit)
        }
        if ($allowDirty) {
            # The router already refused a dirty tree unless -AllowDirtyWorkingTree was given;
            # without passing it on, deploy_web refused again (e.g. another chat's untracked
            # test files) and the router showed only "Web deploy failed with exit code 1".
            $arguments += '-AllowDirty'
        }
        & powershell -NoProfile -ExecutionPolicy Bypass -File $scriptPath @arguments 2>&1
        if ($LASTEXITCODE -ne 0) {
            throw "Web deploy failed with exit code $LASTEXITCODE"
        }
    }
}
elseif (-not $includePos) {
    Write-Info 'Skipping Flutter web deploy because pos was not selected in -Apps.'
}
elseif (-not $SkipWeb) {
    Write-Info 'Skipping Flutter web deploy; target web app is already current or no web-impacting commit delta was detected.'
}
else {
    Write-Info 'Skipping Flutter web deploy because -SkipWeb was requested.'
}

if ($androidReleaseShouldRun) {
    $androidWatcherReleaseType = if ($Environment -eq 'staging') {
        'auto'
    }
    else {
        $effectiveMobileType
    }

    $androidReleaseArgs = @(
        '-Environment', $Environment,
        '-ReleaseType', $androidWatcherReleaseType,
        '-TimeoutMinutes', "$FirebaseTimeoutMinutes",
        '-PollSeconds', "$FirebasePollSeconds",
        '-RunDiscoveryGraceSeconds', "$FirebaseRunDiscoveryGraceSeconds"
    )
    if ($effectiveFlutterCommitSha) {
        $androidReleaseArgs += @('-CommitSha', $effectiveFlutterCommitSha)
    }
    if ($ReleaseNotes) {
        $androidReleaseArgs += @('-ReleaseNotes', $ReleaseNotes)
    }
    if ($Environment -eq 'staging') {
        $androidReleaseArgs += '-SkipIfNoRun'
    }

    Write-Step 'Watching Android release workflow...'
    try {
        $androidReleaseOutput = Invoke-PowerShellScript -ScriptPath $androidReleaseScriptPath -Arguments $androidReleaseArgs
        if ($androidReleaseOutput) {
            Write-Host $androidReleaseOutput
        }
    }
    catch {
        # Exiting here would kill the backend/web jobs mid-deploy (2026-12-28). Report it after them.
        $androidReleaseError = "$($_.Exception.Message)"
        Write-Host "[ERROR] Android release step failed: $androidReleaseError" -ForegroundColor Red
        if ($releaseJobs.Count -gt 0) { Write-Info 'The backend/web deploys keep running; waiting for them before failing.' }
    }
}
else {
    Write-Info 'Skipping Android mobile release workflow for this run.'
}

if ($releaseJobs.Count -gt 0) {
    Write-Step 'Waiting for parallel release jobs to finish...'
    $null = Wait-Job -Job $releaseJobs
    $jobFailures = @()
    foreach ($job in $releaseJobs) {
        # -ErrorAction SilentlyContinue: under 'Stop' the job's own throw used to surface here
        # before its output was printed, so the log showed only the bare exit-code message.
        $jobErrors = @()
        $jobOutput = @(Receive-Job $job -Keep -ErrorAction SilentlyContinue -ErrorVariable jobErrors)
        $jobLines = @($jobOutput | ForEach-Object { "$_" })
        $jobLines | ForEach-Object { Write-Host $_ }
        $jobText = $jobLines -join "`n"

        $reasons = @()
        if ($job.State -ne 'Completed') {
            $reasons += "finished in state $($job.State)"
        }
        foreach ($jobError in $jobErrors) {
            $reasons += "$jobError"
        }
        if ($job.Name -eq 'backend-release') {
            # A zero exit is not proof of a deploy (2026-12-15: 'Deployment cancelled.' exited 0).
            if ($jobText -match 'Deployment cancelled') {
                $reasons += "deploy_backend printed 'Deployment cancelled' - nothing was deployed to $Environment"
            }
            if ($jobText -notmatch 'Deployment completed successfully') {
                $reasons += "deploy_backend never printed 'Deployment completed successfully'"
            }
            if ($BackendCommitSha -and $jobText -notmatch "(?im)^\[INFO\]\s+jarz_pos:\s+$([regex]::Escape($BackendCommitSha))\s*$") {
                $reasons += "deployed heads do not show jarz_pos at the pinned $BackendCommitSha"
            }
            if ($SocialCommitSha -and $jobText -notmatch "(?im)^\[INFO\]\s+jarz_social:\s+$([regex]::Escape($SocialCommitSha))\s*$") {
                $reasons += "deployed heads do not show jarz_social at the pinned $SocialCommitSha"
            }
        }
        if ($reasons.Count -gt 0) {
            $tail = ($jobLines | Where-Object { $_ -and $_.Trim() } | Select-Object -Last 25) -join "`n    "
            $jobFailures += "Release job '$($job.Name)' on $Environment FAILED:`n  - $($reasons -join "`n  - ")`n  Last output lines:`n    $tail"
        }
        Remove-Job $job | Out-Null
    }
    if ($jobFailures.Count -gt 0) {
        foreach ($failure in $jobFailures) {
            Write-Host "[ERROR] $failure" -ForegroundColor Red
        }
        if ($androidReleaseError) { $jobFailures += "Android release on $Environment FAILED:`n  $androidReleaseError" }
        throw ($jobFailures -join "`n`n")
    }
}
if ($androidReleaseError) {
    $jobsNote = if ($releaseJobs.Count -gt 0) { ' (the backend/web deploys above finished OK)' } else { '' }
    throw "Android release on $Environment FAILED${jobsNote}:`n  $androidReleaseError"
}

# Studio / Staff / Courier: dispatched LAST, after the backend job above has finished, so the
# per-app update gate their release verifies already exists on the server. Production only.
$dispatchedApps = @()
foreach ($appName in @($extraAppWorkflows.Keys | Where-Object { $selectedApps -contains $_ })) {
    if ($Environment -ne 'production') {
        Write-Info "Skipping $appName dispatch: on staging it releases by itself on every push to main."
        continue
    }
    Test-CommandAvailable 'gh'
    $spec = $extraAppWorkflows[$appName]
    if ($spec.Repo -eq 'poparab/jarz_pos_mobile') {
        # A dispatch builds the tip of main, not a pinned SHA. Say so when the caller pinned one.
        $remoteMain = ((Invoke-GitText -RepositoryPath $repoRoot -Arguments @('ls-remote', 'origin', 'refs/heads/main')) -split '\s+')[0]
        if ($effectiveFlutterCommitSha -and $remoteMain -and -not (Test-SameCommit $effectiveFlutterCommitSha $remoteMain)) {
            Write-Warn "$appName builds the tip of main ($($remoteMain.Substring(0, 8))), not the pinned commit $effectiveFlutterCommitSha."
        }
    }
    $ghArgs = Get-ExtraAppDispatchArgs $appName
    Write-Step "Dispatching $appName production release..."
    $ghOutput = & gh @ghArgs 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "gh $($ghArgs -join ' ') failed ($LASTEXITCODE)`n$($ghOutput -join "`n")"
    }
    $dispatchedApps += $appName
    Write-Info "$appName dispatched. Follow it: gh run list --repo $($spec.Repo) --workflow $($spec.Workflow) --limit 1"
}
if ($dispatchedApps.Count -gt 0) {
    Write-Info "Dispatched: $($dispatchedApps -join ', '). Each verifies its own download page and update gate; check the runs before calling the release done."
}

if (-not $PlanOnly) { Write-ReleaseTiming -Env $Environment -Phase $legPhaseName -StartedUtc $legStartedUtc -Result 'ok' }
Write-Host ''
Write-Info 'Smart release router completed successfully'
Write-Host ''

param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('staging', 'production')]
    [string]$Environment,

    [ValidateSet('auto', 'apk', 'patch', 'full_apk', 'shorebird_patch')]
    [string]$ReleaseType = 'auto',

    [string]$CommitSha,
    [string]$ReleaseVersion,
    [string]$ReleaseNotes,
    [int]$TimeoutMinutes = 45,
    [int]$PollSeconds = 10,
    [int]$RunDiscoveryGraceSeconds = 60,
    [switch]$SkipIfNoRun,
    [switch]$ForceTrigger,
    # Skip the prebuilt-patch fast path (production shorebird_patch) and always run the full build.
    [switch]$NoFastPath,
    [string]$MobileRepoPath
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $MobileRepoPath) {
    $MobileRepoPath = $repoRoot
}

$workflowName = 'Android Release'
$githubRepo = $null
$classifierScriptPath = Join-Path $PSScriptRoot 'classify_mobile_release.ps1'

function Write-Info([string]$Message) {
    Write-Host "[INFO] $Message" -ForegroundColor Green
}

function Write-Step([string]$Message) {
    Write-Host "[STEP] $Message" -ForegroundColor Cyan
}

function Test-CommandAvailable([string]$CommandName) {
    if (-not (Get-Command $CommandName -ErrorAction SilentlyContinue)) {
        throw "$CommandName is required but was not found in PATH"
    }
}

function Invoke-ToolText {
    param(
        [Parameter(Mandatory = $true)]
        [string]$CommandName,

        [Parameter(Mandatory = $true)]
        [string[]]$Arguments
    )

    $previousNativeErrorPreference = $PSNativeCommandUseErrorActionPreference
    $PSNativeCommandUseErrorActionPreference = $false
    try {
        $output = & $CommandName @Arguments 2>&1
    }
    finally {
        $PSNativeCommandUseErrorActionPreference = $previousNativeErrorPreference
    }

    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
        throw "$CommandName $($Arguments -join ' ') failed ($exitCode)`n$($output -join "`n")"
    }

    return ($output -join "`n").TrimEnd()
}

function Invoke-Git {
    param([string[]]$Arguments)

    $safeDirectory = $MobileRepoPath -replace '\\', '/'
    return Invoke-ToolText -CommandName 'git' -Arguments (@('-c', "safe.directory=$safeDirectory", '-c', 'http.version=HTTP/1.1', '-C', $MobileRepoPath) + $Arguments)
}

function Invoke-Gh {
    param([string[]]$Arguments)

    $previousPager = $env:GH_PAGER
    $env:GH_PAGER = 'cat'
    try {
        return Invoke-ToolText -CommandName 'gh' -Arguments (@('-R', $githubRepo) + $Arguments)
    }
    finally {
        $env:GH_PAGER = $previousPager
    }
}

function Invoke-GhJson {
    param([string[]]$Arguments)

    $raw = Invoke-Gh -Arguments $Arguments
    if ([string]::IsNullOrWhiteSpace($raw)) {
        return $null
    }

    # Windows PowerShell 5.1 emits a JSON array as ONE object; going through a variable makes
    # the function return its items, so @(Invoke-GhJson ...) is a flat list (2026-12-28 crash).
    $parsed = $raw | ConvertFrom-Json
    return $parsed
}

function Get-OriginMainHead {
    $lsRemote = (Invoke-Git -Arguments @('ls-remote', 'origin', 'refs/heads/main')).Trim()
    if (-not $lsRemote) {
        throw 'Could not resolve origin/main head from the mobile repo'
    }

    return ($lsRemote -split '\s+')[0]
}

function Get-GitHubRepoSlug {
    $remoteUrl = (Invoke-Git -Arguments @('remote', 'get-url', 'origin')).Trim()
    if (-not $remoteUrl) {
        throw 'Could not resolve origin remote URL from the mobile repo'
    }

    if ($remoteUrl -match 'github\.com[:/]+([^/]+)/(.+?)(?:\.git)?$') {
        return "$($Matches[1])/$($Matches[2])"
    }

    throw "Unsupported GitHub remote URL: $remoteUrl"
}

function Get-ChangedPathsForCommit([string]$Sha) {
    $output = Invoke-Git -Arguments @('show', '--pretty=format:', '--name-only', $Sha)
    return @(
        $output -split "`r?`n" |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
            ForEach-Object { $_.Trim() }
    )
}

function Invoke-MobileClassifier([string[]]$Paths) {
    $output = & $classifierScriptPath -RepoPath $MobileRepoPath -ChangedPath $Paths -Format Env 2>&1
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
        throw "classify_mobile_release.ps1 failed ($exitCode)`n$($output -join "`n")"
    }

    $map = @{}
    foreach ($line in ($output -join "`n") -split "`r?`n") {
        if ($line -match '^(?<key>[A-Z0-9_]+)=(?<value>.*)$') {
            $map[$Matches['key']] = $Matches['value']
        }
    }

    return $map
}

function Find-WorkflowRun {
    param(
        [Parameter(Mandatory = $true)]
        [string]$EventName,

        [Parameter(Mandatory = $true)]
        [string]$HeadSha,

        [string]$ExpectedTitle
    )

    $runs = Invoke-GhJson -Arguments @(
        'run', 'list',
        '--workflow', $workflowName,
        '--branch', 'main',
        '--limit', '20',
        '--json', 'databaseId,displayTitle,event,headSha,status,conclusion,url,createdAt'
    )

    $runList = @($runs)
    if (-not $runList -or $runList.Count -eq 0) {
        return $null
    }

    $matchingRuns = @(
        $runList |
            Where-Object {
                $_.event -eq $EventName -and
                $_.headSha -eq $HeadSha -and
                ([string]::IsNullOrWhiteSpace($ExpectedTitle) -or $_.displayTitle -like "*$ExpectedTitle*")
            } |
            Sort-Object -Property databaseId -Descending
    )

    if ($matchingRuns.Count -eq 0) {
        return $null
    }

    return $matchingRuns[0]
}

function Get-WorkflowRunState([string]$RunId) {
    return Invoke-GhJson -Arguments @(
        'run', 'view', $RunId,
        '--json', 'status,conclusion,url,displayTitle,headSha,workflowName'
    )
}

function Resolve-ProductionPatchReleaseVersion([string]$ExplicitReleaseVersion) {
    # One implementation, shared with the workflow's "Resolve production patch
    # base release" step: the build /pos/download/ serves, never a run list.
    Write-Step 'Resolving the production patch base from the download page...'
    $resolver = Join-Path $PSScriptRoot 'resolve_prod_patch_base.ps1'
    $resolvedVersion = & $resolver -RequestedVersion $ExplicitReleaseVersion | Select-Object -Last 1
    if ([string]::IsNullOrWhiteSpace("$resolvedVersion")) {
        throw 'Could not resolve the production patch release version.'
    }
    Write-Info "Resolved production patch release version: $resolvedVersion"
    return "$resolvedVersion"
}

# Production shorebird_patch fast path. pos-prod-patch-prebuild.yml builds the production patch
# for every push to main and parks it on pre-<sha12>-* tracks; pos-prod-patch-promote.yml moves
# those onto beta/stable in seconds. Returns $true only when the promote run succeeded. Any
# other outcome returns $false and the caller runs today's full build, so this can only ever
# make a release faster, never different.
function Invoke-PrebuiltPatchPromotion([string]$Sha, [string]$BaseVersion) {
    $prebuildWorkflow = 'pos-prod-patch-prebuild.yml'
    $promoteWorkflow = 'pos-prod-patch-promote.yml'
    Write-Step 'Looking for a prebuilt production patch for this commit...'
    $waitUntil = (Get-Date).AddMinutes(25)
    $prebuild = $null
    while ($true) {
        $runs = @(Invoke-GhJson -Arguments @('run', 'list', '--workflow', $prebuildWorkflow, '--commit', $Sha, '--limit', '5', '--json', 'databaseId,status,conclusion,url'))
        $prebuild = $runs | Sort-Object -Property databaseId -Descending | Select-Object -First 1
        if (-not $prebuild) { Write-Info 'No prebuild run exists for this commit; using the full build.'; return $false }
        if ($prebuild.status -eq 'completed') { break }
        if ((Get-Date) -ge $waitUntil) { Write-Info 'Prebuild still running after 25 min; using the full build.'; return $false }
        Write-Info "Prebuild run $($prebuild.databaseId) is $($prebuild.status); waiting for it (it is faster than building again)..."
        Start-Sleep -Seconds 30
    }
    if ($prebuild.conclusion -ne 'success') { Write-Info "Prebuild run $($prebuild.databaseId) ended $($prebuild.conclusion); using the full build."; return $false }

    $dispatchedAt = (Get-Date).ToUniversalTime().AddSeconds(-5)
    try {
        Invoke-Gh -Arguments @('workflow', 'run', $promoteWorkflow, '--ref', 'main', '-f', "sha=$Sha", '-f', "release_version=$BaseVersion") | Out-Null
    } catch {
        Write-Info "Could not dispatch the promote workflow ($($_.Exception.Message)); using the full build."
        return $false
    }
    Write-Info 'Promote workflow dispatched'
    $promote = $null
    $deadline = (Get-Date).AddMinutes(10)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 5
        $list = @(Invoke-GhJson -Arguments @('run', 'list', '--workflow', $promoteWorkflow, '--event', 'workflow_dispatch', '--limit', '10', '--json', 'databaseId,displayTitle,status,conclusion,url,createdAt'))
        $promote = $list | Where-Object { $_.displayTitle -like "*$Sha*" -and $_.displayTitle -notlike '*(dry run)*' -and ([datetime]$_.createdAt).ToUniversalTime() -ge $dispatchedAt } |
            Sort-Object -Property databaseId -Descending | Select-Object -First 1
        if ($promote -and $promote.status -eq 'completed') { break }
    }
    if (-not $promote -or $promote.status -ne 'completed') { Write-Info 'Promote run did not finish in 10 min; using the full build.'; return $false }
    Write-Info "Promote run: $($promote.url) -> $($promote.conclusion)"
    return ($promote.conclusion -eq 'success')
}

function Get-ExpectedRunTitle([string]$EventName, [string]$ResolvedReleaseType) {
    if ($EventName -eq 'workflow_dispatch') {
        return $ResolvedReleaseType
    }

    return $null
}

Test-CommandAvailable 'git'
Test-CommandAvailable 'gh'

if (-not (Test-Path $MobileRepoPath)) {
    throw "Mobile repo not found at $MobileRepoPath"
}

if (-not (Test-Path $classifierScriptPath)) {
    throw "Mobile release classifier not found at $classifierScriptPath"
}

$githubRepo = Get-GitHubRepoSlug

if (-not $CommitSha) {
    $CommitSha = (Invoke-Git -Arguments @('rev-parse', 'HEAD')).Trim()
}
elseif ($CommitSha.Trim().Length -lt 40) {
    # A short SHA never equals the 40-char origin head below (2026-12-15: 4f7daa960 was refused
    # as "not the current origin/main head (4f7daa960d6a...)"). Resolve it to the full SHA.
    $CommitSha = (Invoke-Git -Arguments @('rev-parse', '--verify', "$($CommitSha.Trim())^{commit}")).Trim()
}
$CommitSha = $CommitSha.Trim().ToLowerInvariant()

$originMainHead = Get-OriginMainHead
if ($CommitSha -ne $originMainHead) {
    throw "Commit $CommitSha is not the current origin/main head ($originMainHead). Push main before waiting for the Android release workflow."
}

$classifier = Invoke-MobileClassifier -Paths (Get-ChangedPathsForCommit $CommitSha)
$classifiedType = $classifier['MOBILE_RELEASE_TYPE']
$classifiedReason = $classifier['MOBILE_RELEASE_REASON']

$effectiveReleaseType = switch ($ReleaseType) {
    'auto' {
        if ($classifiedType -eq 'shorebird_patch') {
            'shorebird_patch'
        }
        elseif ($classifiedType -eq 'none') {
            'none'
        }
        else {
            'full_apk'
        }
    }
    'apk' { 'full_apk' }
    'patch' { 'shorebird_patch' }
    default { $ReleaseType }
}

if ($effectiveReleaseType -eq 'none') {
    Write-Info 'Classifier reports no mobile runtime changes. Skipping Android release workflow wait.'
    Write-Output 'ANDROID_RELEASE_ACTION=skipped'
    exit 0
}

$config = switch ($Environment) {
    'staging' {
        @{
            EventName = 'push'
            TriggerWorkflow = $false
            SummaryLabel = 'staging'
        }
    }
    'production' {
        @{
            EventName = 'workflow_dispatch'
            TriggerWorkflow = $true
            SummaryLabel = 'production'
        }
    }
}

Write-Host ''
Write-Info "Watching Android release workflow for $($config.SummaryLabel)"
Write-Info "Release type: $effectiveReleaseType"
Write-Info "Classifier: $classifiedReason"
Write-Info "Commit: $CommitSha"
Write-Host ''

$resolvedReleaseVersion = $ReleaseVersion
if ($Environment -eq 'production' -and $effectiveReleaseType -eq 'shorebird_patch') {
    $resolvedReleaseVersion = Resolve-ProductionPatchReleaseVersion $ReleaseVersion
}

$run = $null
if ($config.TriggerWorkflow) {
    if (-not $ForceTrigger) {
            $run = Find-WorkflowRun -EventName $config.EventName -HeadSha $CommitSha -ExpectedTitle (Get-ExpectedRunTitle -EventName $config.EventName -ResolvedReleaseType $effectiveReleaseType)
        if ($run) {
            Write-Info "Reusing existing workflow run $($run.databaseId) for this commit"
            Write-Info "Run URL: $($run.url)"
            Write-Host ''
        }
    }

    if (-not $run -and $Environment -eq 'production' -and $effectiveReleaseType -eq 'shorebird_patch' -and -not $NoFastPath -and -not $ForceTrigger) {
        if (Invoke-PrebuiltPatchPromotion -Sha $CommitSha -BaseVersion $resolvedReleaseVersion) {
            Write-Info 'Production patch published from the prebuilt pair (beta then stable).'
            Write-Output 'ANDROID_RELEASE_ACTION=completed'
            exit 0
        }
        Write-Info 'Falling back to the full production patch build.'
    }

    if (-not $run) {
        Write-Step 'Triggering Android release workflow...'
        $workflowArgs = @('workflow', 'run', $workflowName, '--ref', 'main')
        $workflowArgs += @('-f', "environment=$Environment")
        $workflowArgs += @('-f', "release_type=$effectiveReleaseType")
        if ($effectiveReleaseType -eq 'shorebird_patch' -and -not [string]::IsNullOrWhiteSpace($resolvedReleaseVersion)) {
            $workflowArgs += @('-f', "release_version=$resolvedReleaseVersion")
        }
        if ($ReleaseNotes) {
            $workflowArgs += @('-f', "release_notes=$ReleaseNotes")
        }

        Invoke-Gh -Arguments $workflowArgs | Out-Null
        Write-Info 'Workflow dispatch submitted'
        Write-Host ''
    }
}

$deadline = (Get-Date).AddMinutes($TimeoutMinutes)
$discoveryDeadline = (Get-Date).AddSeconds($RunDiscoveryGraceSeconds)

Write-Step 'Waiting for matching GitHub Actions run...'
while (-not $run) {
    if ((Get-Date) -ge $deadline) {
        throw "Timed out after $TimeoutMinutes minutes waiting for the Android release workflow run to appear."
    }

    if ($SkipIfNoRun -and (Get-Date) -ge $discoveryDeadline) {
        Write-Info 'No matching Android release workflow run was found for this commit. Skipping wait.'
        Write-Output 'ANDROID_RELEASE_ACTION=skipped'
        exit 0
    }

    $run = Find-WorkflowRun -EventName $config.EventName -HeadSha $CommitSha -ExpectedTitle (Get-ExpectedRunTitle -EventName $config.EventName -ResolvedReleaseType $effectiveReleaseType)
    if (-not $run) {
        Start-Sleep -Seconds $PollSeconds
    }
}

Write-Info "Found workflow run $($run.databaseId)"
Write-Info "Run URL: $($run.url)"
Write-Host ''

$lastStatus = ''
while ($true) {
    if ((Get-Date) -ge $deadline) {
        throw "Timed out after $TimeoutMinutes minutes waiting for the Android release workflow to finish."
    }

    $state = Get-WorkflowRunState -RunId "$($run.databaseId)"
    $statusSummary = if ($state.status -eq 'completed') {
        "$($state.status)/$($state.conclusion)"
    }
    else {
        $state.status
    }

    if ($statusSummary -ne $lastStatus) {
        Write-Info "Android release workflow status: $statusSummary"
        $lastStatus = $statusSummary
    }

    if ($state.status -eq 'completed') {
        Write-Host ''
        if ($state.conclusion -ne 'success') {
            throw "Android release workflow failed. See $($state.url)"
        }

        Write-Info 'Android release workflow completed successfully'
        Write-Info "Run URL: $($state.url)"
        Write-Output 'ANDROID_RELEASE_ACTION=completed'
        Write-Host ''
        break
    }

    Start-Sleep -Seconds $PollSeconds
}

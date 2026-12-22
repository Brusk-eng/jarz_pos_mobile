#Requires -Version 5.1
<#
.SYNOPSIS
  Publishes a PRODUCTION Shorebird patch that pos-prod-patch-prebuild.yml already built.

.DESCRIPTION
  The prebuild workflow runs `shorebird patch` for the production app on every push to
  main that the classifier calls shorebird_patch, but parks the two patches on custom
  tracks no device reads:  pre-<sha12>-beta  and  pre-<sha12>-stable.
  Releasing is then two `shorebird patches set-track` calls (seconds) instead of two
  ~5 minute builds. Same end state as firebase-app-distribution.yml's production patch
  (beta first, then stable; managers read beta, everyone else stable).

  Exit codes (the caller falls back to the full build on any non-zero):
    0  promoted and verified (with -DryRun: ready to promote)
    1  the patch list could not be read (nothing changed)
    3  no prebuilt patch pair for this commit on this release (nothing changed)
    4  refused: a patch with a higher number is already live on beta/stable (nothing changed)
    5  set-track or the verification failed (state may be partial; read the log)

.NOTES
  -DryRun does every check and stops before set-track: nothing reaches a phone.
  Test: scripts/tests/promote_prod_patch_test.ps1 (fake CLI, no network).
#>
param(
    [Parameter(Mandatory = $true)] [string]$Sha,
    [Parameter(Mandatory = $true)] [string]$ReleaseVersion,
    [string]$Flavor = 'production',
    [switch]$ListOnly,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $repoRoot

function Write-Note([string]$m) { Write-Host "[promote-prod-patch] $m" }

# Reads `--json`, never the text table: CI always runs the newest Shorebird CLI, and a new
# platform column in the table made every patch invisible (run of 2026-12-22).
# Output that cannot be read is an error, so it can never be mistaken for "no patches".
function Get-PatchList {
    # stdout only. Progress lines may surround the envelope, which is a single line.
    $lines = @(& shorebird patches list --release-version $ReleaseVersion --flavor $Flavor --json | ForEach-Object { "$_" })
    $code = $LASTEXITCODE
    if ($code -ne 0) { throw "shorebird patches list failed ($code): $($lines -join ' ')" }
    $json = $lines | Where-Object { $_ -match '^\s*\{.*\}\s*$' } | Select-Object -Last 1
    if (-not $json) { throw "shorebird patches list returned no JSON: $($lines -join ' ')" }
    $envelope = $json | ConvertFrom-Json
    if ($envelope.status -ne 'success' -or -not $envelope.data -or $envelope.data.PSObject.Properties.Name -notcontains 'patches') {
        throw "shorebird patches list returned an unexpected answer: $json"
    }
    foreach ($p in @($envelope.data.patches)) {
        # One entry per platform. `platform` is absent on patches older than the field (Android only).
        if ($null -eq $p -or ($p.platform -and $p.platform -ne 'android')) { continue }
        [pscustomobject]@{
            Number = [int]$p.number
            Track = "$($p.channel)"
            RolledBack = [bool]$p.is_rolled_back
        }
    }
}

if ($Sha.Length -lt 12) { throw "Sha must be at least 12 characters (got '$Sha')." }
$short = $Sha.Substring(0, 12).ToLowerInvariant()
$betaTrack = "pre-$short-beta"
$stableTrack = "pre-$short-stable"

$patches = @(Get-PatchList)
Write-Note "Release $ReleaseVersion has $($patches.Count) patch(es)."
$pb = $patches | Where-Object { $_.Track -eq $betaTrack -and -not $_.RolledBack } | Sort-Object Number | Select-Object -Last 1
$ps = $patches | Where-Object { $_.Track -eq $stableTrack -and -not $_.RolledBack } | Sort-Object Number | Select-Object -Last 1
if ($ListOnly) { $patches | Format-Table | Out-String | Write-Host; return }
if (-not $pb -or -not $ps) {
    Write-Note "No prebuilt pair ($betaTrack / $stableTrack) on release $ReleaseVersion."
    exit 3
}

# Devices take the highest-numbered patch on their track. Promoting an older number
# beneath a newer live one would change nothing for them and hide the mismatch.
$newerBeta = @($patches | Where-Object { $_.Track -eq 'beta' -and -not $_.RolledBack -and $_.Number -gt $pb.Number })
$newerStable = @($patches | Where-Object { $_.Track -eq 'stable' -and -not $_.RolledBack -and $_.Number -gt $ps.Number })
if ($newerBeta.Count -gt 0 -or $newerStable.Count -gt 0) {
    Write-Note "Refusing: a newer patch is already live (beta: $(($newerBeta | ForEach-Object Number) -join ',') stable: $(($newerStable | ForEach-Object Number) -join ',')). The full build produces a higher number."
    exit 4
}

if ($DryRun) {
    Write-Note "Dry run: would promote beta=#$($pb.Number) stable=#$($ps.Number). Nothing changed."
    exit 0
}

# beta first, then stable: the same order as the full-build path ("beta >= stable").
foreach ($step in @(@{ N = $pb.Number; T = 'beta' }, @{ N = $ps.Number; T = 'stable' })) {
    Write-Note "Patch $($step.N) -> $($step.T)"
    & shorebird patches set-track --release $ReleaseVersion --patch $step.N --track $step.T --flavor $Flavor
    if ($LASTEXITCODE -ne 0) { Write-Note "set-track patch $($step.N) -> $($step.T) failed ($LASTEXITCODE)"; exit 5 }
}

$after = @(Get-PatchList)
$okBeta = $after | Where-Object { $_.Number -eq $pb.Number -and $_.Track -eq 'beta' }
$okStable = $after | Where-Object { $_.Number -eq $ps.Number -and $_.Track -eq 'stable' }
if (-not $okBeta -or -not $okStable) { Write-Note 'Verification failed: tracks not as expected after set-track.'; exit 5 }

Write-Note "Promoted $short on release ${ReleaseVersion}: beta=#$($pb.Number) stable=#$($ps.Number)."
if ($env:GITHUB_OUTPUT) {
    "beta_patch=$($pb.Number)", "stable_patch=$($ps.Number)" | Out-File -FilePath $env:GITHUB_OUTPUT -Append -Encoding utf8
}
exit 0

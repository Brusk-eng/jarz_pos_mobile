#Requires -Version 5.1
<#
  promote_prod_patch.ps1 against a fake `shorebird` CLI. No network, no real patch is touched.
  Run: powershell -NoProfile -ExecutionPolicy Bypass -File scripts\tests\promote_prod_patch_test.ps1
#>
$ErrorActionPreference = 'Stop'
$script = Join-Path (Split-Path -Parent $PSScriptRoot) 'promote_prod_patch.ps1'
$sha = '2effbf98be24ae8ad5bd123fdc32ec9ddda3a9d7'
$global:fake = @{}

# Functions win over executables in command lookup, so the script under test calls this one.
function global:shorebird {
    $a = @($args | ForEach-Object { "$_" })
    if ($a[1] -eq 'set-track') {
        $n = [int]$a[[array]::IndexOf($a, '--patch') + 1]
        $t = $a[[array]::IndexOf($a, '--track') + 1]
        $global:fake.Moves += "$n>$t"
        foreach ($p in $global:fake.Patches) { if ($p.number -eq $n) { $p.channel = $t } }
        $global:LASTEXITCODE = 0
        return
    }
    $global:LASTEXITCODE = $global:fake.Exit
    'Fetching releases...'
    if ($global:fake.Raw) { $global:fake.Raw; return }
    if ($a -notcontains '--json') { '#5  android  track: pre-2effbf98be24-beta'; return }
    @{ status = 'success'; data = @{ patches = @($global:fake.Patches) }; meta = @{ version = 'x' } } | ConvertTo-Json -Depth 6 -Compress
}

function New-Patch($n, $track, $platform = 'android', $rolled = $false) {
    $h = @{ id = $n; number = $n; artifacts = @(); is_rolled_back = $rolled; channel = $track }
    if ($platform) { $h.platform = $platform }
    return $h
}
function New-Pair($platform = 'android') {
    New-Patch 5 'pre-2effbf98be24-beta' $platform
    New-Patch 6 'pre-2effbf98be24-stable' $platform
}

$cases = @(
    @{ Name = 'promotes the pair'; Patches = @(New-Patch 3 'beta') + @(New-Patch 4 'stable') + @(New-Pair); Code = 0; Moves = '5>beta,6>stable' }
    @{ Name = 'dry run moves nothing'; Patches = @(New-Pair); Dry = $true; Code = 0; Moves = '' }
    @{ Name = 'refuses under a newer live patch'; Patches = @(New-Pair) + @(New-Patch 7 'beta') + @(New-Patch 8 'stable'); Code = 4; Moves = '' }
    @{ Name = 'a rolled back newer patch does not block'; Patches = @(New-Pair) + @(New-Patch 7 'stable' 'android' $true); Code = 0; Moves = '5>beta,6>stable' }
    @{ Name = 'iOS patches are ignored'; Patches = @(New-Pair) + @(New-Patch 9 'stable' 'ios'); Code = 0; Moves = '5>beta,6>stable' }
    @{ Name = 'patches without a platform field count'; Patches = @(New-Pair ''); Code = 0; Moves = '5>beta,6>stable' }
    @{ Name = 'no pair for this commit'; Patches = @(New-Patch 1 'stable'); Code = 3; Moves = '' }
    @{ Name = 'a release with no patches'; Patches = @(); Code = 3; Moves = '' }
    @{ Name = 'unreadable output is an error'; Raw = '#5  android  track: beta'; Code = 'throw'; Moves = '' }
    @{ Name = 'a failed list is an error'; Raw = '{"status":"error","error":{"code":"fetch_failed"}}'; Exit = 70; Code = 'throw'; Moves = '' }
    @{ Name = 'an answer without patches is an error'; Raw = '{"status":"success","data":{"other":1}}'; Code = 'throw'; Moves = '' }
)

$failed = 0
$savedOutput = $env:GITHUB_OUTPUT
$env:GITHUB_OUTPUT = ''
Push-Location
foreach ($c in $cases) {
    $global:fake = @{ Patches = $c.Patches; Raw = $c.Raw; Exit = [int]$c.Exit; Moves = @() }
    try {
        & $script -Sha $sha -ReleaseVersion '1.0.0+1' -DryRun:([bool]$c.Dry) *> $null
        $code = $LASTEXITCODE
    }
    catch { $code = 'throw' }
    $moves = $global:fake.Moves -join ','
    $ok = ("$code" -eq "$($c.Code)") -and ($moves -eq $c.Moves)
    if (-not $ok) { $failed++ }
    $verdict = if ($ok) { 'PASS' } else { 'FAIL' }
    Write-Host "$verdict  $($c.Name)  (code=$code moves=$moves)"
}
Pop-Location
$env:GITHUB_OUTPUT = $savedOutput

if ($failed) { Write-Host "$failed case(s) failed"; exit 1 }
Write-Host 'All cases passed.'
exit 0

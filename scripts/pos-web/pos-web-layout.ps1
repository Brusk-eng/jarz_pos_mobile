# Shared by scripts/deploy_web.ps1 and scripts/publish_apk.ps1 (dot-sourced). Defines the server-side
# "live layout" of the pos-web container and the only operations that touch it. No docker command
# runs on a normal deploy; see scripts/pos-web/Dockerfile for the layout.
#
#   /home/ubuntu/pos-web/live/releases/<app>-<utc id>-<sha7>/   one directory per deployed build
#   /home/ubuntu/pos-web/live/{pos,studio,staff}                relative symlinks to the current release
#   <release>/download                                          symlink into the APK store mount
#   /home/ubuntu/pos-web/downloads                              durable APK store (bind-mounted at live/_downloads)
#   /home/ubuntu/pos-web/conf.d/pos.conf                        nginx config (bind-mounted)
#
# Callers must define Write-Info and Write-Step (both scripts do). Every function takes the ssh
# target and key explicitly. All remote work that changes state runs under
# `flock -w 900 -E 75 /home/ubuntu/pos-web/.rebuild.lock`, the same lock the old rebuild used, so
# concurrent publishers and deployers (CI or local) still serialise.

$script:PosWebRoot = '/home/ubuntu/pos-web'
$script:PosWebLock = '/home/ubuntu/pos-web/.rebuild.lock'

# Runs a shell script on the server. The script travels as base64 (no quoting problems, no double
# quotes on the ssh command line) and is written to a temp file, so nothing in it can read the script
# itself from stdin. -Lock holds the pos-web lock for the whole script.
function Invoke-PosWebRemoteScript {
    param(
        [Parameter(Mandatory = $true)][string]$SshTarget,
        [Parameter(Mandatory = $true)][string]$SshKeyPath,
        [Parameter(Mandatory = $true)][string]$Script,
        [switch]$Lock,
        [switch]$IgnoreExitCode
    )

    $text = $Script -replace "`r`n", "`n"
    $b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($text))
    $runner = if ($Lock) { "flock -w 900 -E 75 $($script:PosWebLock) sh `$f" } else { 'sh $f' }
    $command = 'f=$(mktemp) ; echo ' + $b64 + ' | base64 -d > $f ; ' + $runner + ' ; rc=$? ; rm -f $f ; exit $rc'
    $output = ssh -n -q -o BatchMode=yes -o StrictHostKeyChecking=no -o ConnectTimeout=10 -o ServerAliveInterval=15 -o ServerAliveCountMax=3 -i $SshKeyPath $SshTarget $command 2>&1
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0 -and -not $IgnoreExitCode) {
        throw "Remote script failed ($exitCode):`n$($output -join "`n")"
    }
    return ($output -join "`n").TrimEnd()
}

# The tracked compose file with LF endings; production serves erp.orderjarz.com, the tracked file
# carries the staging Host() rule.
function Get-PosWebComposeText {
    param([Parameter(Mandatory = $true)][string]$Environment, [Parameter(Mandatory = $true)][string]$PosWebDir)
    $text = [System.IO.File]::ReadAllText((Join-Path $PosWebDir 'docker-compose.yml')) -replace "`r`n", "`n"
    if ($Environment -eq 'production') {
        $text = $text -replace 'erpstg\.orderjarz\.com', 'erp.orderjarz.com'
    }
    return $text
}

function Get-PosWebTextSha256([string]$Text) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Text))
    }
    finally {
        $sha.Dispose()
    }
    return (($bytes | ForEach-Object { $_.ToString('x2') }) -join '')
}

function Send-PosWebFile {
    param([string]$SshTarget, [string]$SshKeyPath, [string]$LocalPath, [string]$RemotePath)
    & scp -o BatchMode=yes -o StrictHostKeyChecking=no -o ConnectTimeout=15 -o ServerAliveInterval=15 -o ServerAliveCountMax=3 -i $SshKeyPath $LocalPath "${SshTarget}:$RemotePath" 2>&1 | ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -ne 0) { throw "Upload failed: $LocalPath -> $RemotePath" }
}

$script:PosWebCheckScript = @'
R=/home/ubuntu/pos-web
ok=1
m=$(docker inspect pos-web --format '{{range .Mounts}}{{.Destination}} {{end}}' 2>/dev/null || true)
case "$m" in *_downloads*) ;; *) ok=0 ;; esac
[ -L $R/live/pos ] && [ -L $R/live/studio ] && [ -L $R/live/staff ] || ok=0
[ -f $R/conf.d/pos.conf ] || ok=0
rs=$(sha256sum $R/docker-compose.yml 2>/dev/null | cut -d ' ' -f1)
[ "$rs" = "__COMPOSE_SHA__" ] || ok=0
if [ $ok = 1 ]; then echo layout=ok; else echo layout=migrate; fi
'@

# One-time (and compose-change) step. Seeds live/ from the legacy web/, studio-web/, staff-web/
# directories (hard links, so no extra disk), links every release's download entry into the store,
# installs the nginx config, compose file and Dockerfile, and recreates the container ONCE.
# Idempotent: a server that already has the layout and the same compose file is left alone.
$script:PosWebMigrateScript = @'
set -e
exec 2>&1
R=/home/ubuntu/pos-web
cd $R
STAMP=$(date -u +%Y%m%d%H%M%S)
mkdir -p live/releases live/_downloads downloads conf.d
for spec in pos:web studio:studio-web staff:staff-web; do
  app=${spec%%:*}
  legacy=${spec##*:}
  if [ -L live/$app ]; then
    continue
  fi
  rel=live/releases/$app-$STAMP-seed
  rm -rf $rel
  if [ -d $legacy ]; then
    cp -al $legacy $rel 2>/dev/null || { rm -rf $rel; cp -a $legacy $rel; }
  else
    mkdir -p $rel
  fi
  rm -rf $rel/download
  if [ $app = pos ]; then sub=; else sub=/$app; fi
  ln -s /usr/share/nginx/html/_downloads$sub $rel/download
  rm -rf live/$app
  ln -sfn releases/$app-$STAMP-seed live/.$app.tmp
  mv -T live/.$app.tmp live/$app
  echo seeded=$app
done
if [ -f .pos.conf.new ]; then mv -f .pos.conf.new conf.d/pos.conf; fi
if [ -f .Dockerfile.new ]; then mv -f .Dockerfile.new Dockerfile; fi
if [ -f .docker-compose.yml.new ]; then
  if [ -f docker-compose.yml ] && [ ! -f docker-compose.yml.pre-live ]; then cp docker-compose.yml docker-compose.yml.pre-live; fi
  mv -f .docker-compose.yml.new docker-compose.yml
fi
if docker compose version >/dev/null 2>&1; then DC='docker compose'; else DC=docker-compose; fi
$DC build pos-web >/tmp/pos-web-build.log 2>&1 || { cat /tmp/pos-web-build.log; exit 1; }
# Replace in place; only if compose cannot (an orphan container with the fixed name), remove it
# right before the up, never before the build.
if ! $DC up -d --no-deps pos-web >/tmp/pos-web-up.log 2>&1; then
  cat /tmp/pos-web-up.log
  docker rm -f pos-web >/dev/null 2>&1 || true
  $DC up -d --no-deps pos-web
fi
i=0
until docker exec pos-web nginx -t >/dev/null 2>&1; do
  i=$((i+1))
  if [ $i -gt 30 ]; then echo 'pos-web did not come up'; docker logs --tail 20 pos-web; exit 1; fi
  sleep 1
done
echo layout=migrated
'@

# Validates a staged nginx.conf with a throwaway container before it is installed anywhere. The conf
# references only /etc/nginx/mime.types and the html root, so nginx -t needs no other bind mounts.
$script:PosWebValidateScript = @'
set -e
exec 2>&1
cd /home/ubuntu/pos-web
if cmp -s .pos.conf.new conf.d/pos.conf 2>/dev/null; then echo confcheck=ok; exit 0; fi
rm -rf .conf-check
mkdir .conf-check
cp .pos.conf.new .conf-check/pos.conf
if docker run --rm -v /home/ubuntu/pos-web/.conf-check:/etc/nginx/conf.d:ro nginx:alpine nginx -t; then
  rm -rf .conf-check
  echo confcheck=ok
else
  rm -rf .conf-check .pos.conf.new .docker-compose.yml.new .Dockerfile.new
  echo confcheck=FAILED
  exit 1
fi
'@

function Test-PosWebStagedConf {
    param([string]$SshTarget, [string]$SshKeyPath)
    $out = Invoke-PosWebRemoteScript -SshTarget $SshTarget -SshKeyPath $SshKeyPath -Script $script:PosWebValidateScript -IgnoreExitCode
    if ($out -notmatch 'confcheck=ok') { throw "nginx -t rejected the new nginx.conf; the live config and container were not touched:`n$out" }
    Write-Info 'nginx -t on the staged config: ok'
}

function Initialize-PosWebLiveLayout {
    param(
        [Parameter(Mandatory = $true)][string]$SshTarget,
        [Parameter(Mandatory = $true)][string]$SshKeyPath,
        [Parameter(Mandatory = $true)][ValidateSet('staging', 'production')][string]$Environment,
        [Parameter(Mandatory = $true)][string]$PosWebDir
    )

    $composeText = Get-PosWebComposeText -Environment $Environment -PosWebDir $PosWebDir
    $composeSha = Get-PosWebTextSha256 $composeText
    $check = Invoke-PosWebRemoteScript -SshTarget $SshTarget -SshKeyPath $SshKeyPath -Script ($script:PosWebCheckScript.Replace('__COMPOSE_SHA__', $composeSha))
    if ($check -match 'layout=ok') {
        Write-Info 'pos-web live layout already in place (no container work needed)'
        return
    }

    # Staging first, always: production is only migrated (or recreated for a compose change) once
    # staging already runs this exact layout and compose. publish_apk.ps1 also runs this from CI,
    # so without this a production app release could be the first host ever to try it.
    if ($Environment -eq 'production') {
        $stagingSha = Get-PosWebTextSha256 (Get-PosWebComposeText -Environment 'staging' -PosWebDir $PosWebDir)
        $stagingCheck = Invoke-PosWebRemoteScript -SshTarget 'ubuntu@13.36.219.136' -SshKeyPath $SshKeyPath -Script ($script:PosWebCheckScript.Replace('__COMPOSE_SHA__', $stagingSha))
        if ($stagingCheck -notmatch 'layout=ok') {
            throw 'pos-web: staging does not run the live layout with this compose yet. Deploy web to staging first (deploy_web.ps1 -Environment staging, or release_router.ps1 -Environment both); production was NOT touched.'
        }
    }

    Write-Step 'Migrating pos-web to the live bind-mount layout (one container recreate, then swap-only deploys)...'
    $tmp = [System.IO.Path]::GetTempFileName()
    try {
        [System.IO.File]::WriteAllText($tmp, $composeText, (New-Object System.Text.UTF8Encoding($false)))
        Send-PosWebFile $SshTarget $SshKeyPath $tmp "$($script:PosWebRoot)/.docker-compose.yml.new"
    }
    finally {
        Remove-Item -Path $tmp -ErrorAction SilentlyContinue
    }
    $dockerfileText = [System.IO.File]::ReadAllText((Join-Path $PosWebDir 'Dockerfile')) -replace "`r`n", "`n"
    $tmp = [System.IO.Path]::GetTempFileName()
    try {
        [System.IO.File]::WriteAllText($tmp, $dockerfileText, (New-Object System.Text.UTF8Encoding($false)))
        Send-PosWebFile $SshTarget $SshKeyPath $tmp "$($script:PosWebRoot)/.Dockerfile.new"
    }
    finally {
        Remove-Item -Path $tmp -ErrorAction SilentlyContinue
    }
    Send-PosWebFile $SshTarget $SshKeyPath (Join-Path $PosWebDir 'nginx.conf') "$($script:PosWebRoot)/.pos.conf.new"
    Test-PosWebStagedConf -SshTarget $SshTarget -SshKeyPath $SshKeyPath
    $out = Invoke-PosWebRemoteScript -SshTarget $SshTarget -SshKeyPath $SshKeyPath -Script $script:PosWebMigrateScript -Lock
    foreach ($line in ($out -split "`r?`n")) {
        if ($line -match '^(seeded|layout)=') { Write-Info $line }
    }
    if ($out -notmatch 'layout=migrated') { throw "pos-web migration did not report success:`n$out" }
}

$script:PosWebConfScript = @'
set -e
exec 2>&1
cd /home/ubuntu/pos-web
if cmp -s .pos.conf.new conf.d/pos.conf; then
  rm -f .pos.conf.new
  echo conf=unchanged
  exit 0
fi
cp conf.d/pos.conf .pos.conf.prev
mv -f .pos.conf.new conf.d/pos.conf
if docker exec pos-web nginx -t && docker exec pos-web nginx -s reload; then
  echo conf=reloaded
else
  cp .pos.conf.prev conf.d/pos.conf
  docker exec pos-web nginx -s reload || true
  echo conf=REJECTED-restored-previous
  exit 1
fi
'@

# nginx.conf lives in the conf.d mount: a change is `nginx -t` + `nginx -s reload`, never a rebuild.
function Update-PosWebNginxConf {
    param([string]$SshTarget, [string]$SshKeyPath, [string]$LocalConfPath)
    Send-PosWebFile $SshTarget $SshKeyPath $LocalConfPath "$($script:PosWebRoot)/.pos.conf.new"
    Test-PosWebStagedConf -SshTarget $SshTarget -SshKeyPath $SshKeyPath
    $out = Invoke-PosWebRemoteScript -SshTarget $SshTarget -SshKeyPath $SshKeyPath -Script $script:PosWebConfScript -Lock
    foreach ($line in ($out -split "`r?`n")) {
        if ($line -match '^conf=') { Write-Info "nginx $line" }
    }
}

$script:PosWebReleaseScript = @'
set -e
exec 2>&1
R=/home/ubuntu/pos-web
LIVE=$R/live
APP=__APP__
TAR=__TAR__
ID=$(date -u +%Y%m%d%H%M%S)-__SHA__
REL=$LIVE/releases/$APP-$ID
NEW=$LIVE/releases/.new-$APP
if [ ! -L $LIVE/$APP ]; then echo 'live layout missing: run the migration first'; exit 1; fi
rm -rf $NEW
mkdir -p $NEW
# The archive comes from Windows tar.exe (bsdtar); GNU tar warns about its extended header
# keywords, which is harmless noise.
tar --warning=no-unknown-keyword -xzf $TAR -C $NEW
rm -f $TAR
# nginx workers run as an unprivileged user: make sure everything extracted is world-readable.
chmod -R a+rX $NEW
# download is a symlink into the store mount (resolved inside the container), so a publish needs no refresh.
rm -rf $NEW/download
if [ $APP = pos ]; then sub=; else sub=/$APP; fi
ln -s /usr/share/nginx/html/_downloads$sub $NEW/download
# nginx serves these .gz copies through `gzip_static on`. Made here, from the files just extracted,
# so none can be stale; the release dir is complete before the symlink points at it.
cd $NEW
find . -path ./download -prune -o -type f -size +1k \( -name '*.js' -o -name '*.mjs' -o -name '*.json' -o -name '*.wasm' -o -name '*.ttf' -o -name '*.otf' -o -name '*.css' -o -name '*.html' -o -name '*.svg' -o -name 'NOTICES' \) -print0 | xargs -0 -r gzip -9 -k -f
gzcount=$(find $NEW -name '*.gz' | wc -l)
mv $NEW $REL
# Atomic swap: build the new symlink beside the live one and rename it over (rename(2) replaces it).
cd $LIVE
ln -sfn releases/$APP-$ID .$APP.tmp
mv -T .$APP.tmp $APP
# Keep the 3 newest releases of this app; never remove the one now live.
cur=$(readlink $APP)
ls -1d releases/$APP-* | sort -r | tail -n +4 | while read -r d; do
  if [ "$d" != "$cur" ]; then rm -rf "$d"; fi
done
echo precompressed_files=$gzcount
echo release=$APP-$ID
'@

# Extracts the uploaded tar.gz into a new release and swaps the app's symlink to it.
function Publish-PosWebRelease {
    param([string]$SshTarget, [string]$SshKeyPath, [string]$App, [string]$RemoteTar, [string]$ShortSha)
    $sha = ($ShortSha -replace '[^0-9a-zA-Z]', '')
    if (-not $sha) { $sha = 'nosha' }
    $s = $script:PosWebReleaseScript.Replace('__APP__', $App).Replace('__TAR__', $RemoteTar).Replace('__SHA__', $sha)
    return (Invoke-PosWebRemoteScript -SshTarget $SshTarget -SshKeyPath $SshKeyPath -Script $s -Lock)
}

$script:PosWebRollbackScript = @'
set -e
exec 2>&1
LIVE=/home/ubuntu/pos-web/live
APP=__APP__
cd $LIVE
if [ ! -L $APP ]; then echo 'live layout missing: nothing to roll back'; exit 1; fi
cur=$(readlink $APP)
found=0
prev=
for r in $(ls -1d releases/$APP-* | sort -r); do
  if [ $found = 1 ]; then prev=$r; break; fi
  if [ "$r" = "$cur" ]; then found=1; fi
done
if [ -z "$prev" ]; then echo "no release older than $cur is kept for $APP"; exit 3; fi
ln -sfn $prev .$APP.tmp
mv -T .$APP.tmp $APP
echo rolled_back_from=$cur
echo rolled_back_to=$prev
'@

# Points the app's symlink at the next older kept release (3 are kept per app).
function Undo-PosWebRelease {
    param([string]$SshTarget, [string]$SshKeyPath, [string]$App)
    $s = $script:PosWebRollbackScript.Replace('__APP__', $App)
    return (Invoke-PosWebRemoteScript -SshTarget $SshTarget -SshKeyPath $SshKeyPath -Script $s -Lock)
}

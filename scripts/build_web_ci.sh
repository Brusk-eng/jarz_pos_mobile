#!/usr/bin/env bash
# Builds one web app for one environment exactly as scripts/deploy_web.ps1 does locally:
# Sentry release id, flutter build (same dart-defines and base-href), then web branding.
# Called by .github/workflows/web-prebuild.yml. Output: build/web (ready to pack).
# deploy_web.ps1 adds release-metadata.json itself after it has the build dir.
# Keep the dart-define lists in step with the local-build branch of deploy_web.ps1.
#
# Usage: scripts/build_web_ci.sh <pos|studio|staff> <staging|production>
set -euo pipefail

cd "$(dirname "$0")/.."

app="${1:-}"
environment="${2:-}"
case "$app" in pos|studio|staff) ;; *) echo "Unsupported app: '$app'" >&2; exit 1 ;; esac
case "$environment" in staging|production) ;; *) echo "Unsupported environment: '$environment'" >&2; exit 1 ;; esac

env_define="$environment"
if [ "$environment" = "production" ]; then env_define="prod"; fi

# Release id + dist: same source as deploy_web.ps1 (tool/release_metadata.dart; staff has its own).
staff_version=""
if [ "$app" = "staff" ]; then
  staff_version="$(head -n 1 staff_version.txt | tr -d '[:space:]')"
  if ! [[ "$staff_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "staff_version.txt must hold x.y.z, got '$staff_version'" >&2
    exit 1
  fi
  staff_build="$(git rev-list --count HEAD)"
  head_sha="$(git rev-parse HEAD)"
  sentry_release="staff-$environment-v$staff_version+$staff_build-${head_sha:0:7}"
  sentry_dist="$staff_build"
else
  meta="$(dart run tool/release_metadata.dart --channel "$environment")"
  sentry_release="$(printf '%s\n' "$meta" | sed -n 's/^RELEASE_ID=//p' | head -n 1 | tr -d '\r')"
  sentry_dist="$(printf '%s\n' "$meta" | sed -n 's/^BUILD_NUMBER=//p' | head -n 1 | tr -d '\r')"
fi
if [ -z "$sentry_release" ]; then
  echo "Could not resolve RELEASE_ID" >&2
  exit 1
fi
echo "[build_web_ci] app=$app env=$environment sentry_release=$sentry_release sentry_dist=$sentry_dist"

case "$app" in
  pos)
    SENTRY_RELEASE="$sentry_release" SENTRY_DIST="$sentry_dist" \
      bash scripts/build_release.sh "$environment" web
    ;;
  studio)
    flutter build web --release -t lib/main_studio.dart --base-href /studio/ \
      --dart-define="ENV=$env_define" \
      --dart-define="SENTRY_ENVIRONMENT=$environment" \
      --dart-define="SENTRY_RELEASE=$sentry_release" \
      --dart-define="SENTRY_DIST=$sentry_dist" \
      --dart-define-from-file=".env.$env_define"
    ;;
  staff)
    flutter build web --release -t lib/main_staff.dart --base-href /staff/ \
      --build-name="$staff_version" --build-number="$sentry_dist" \
      --dart-define="ENV=$env_define" \
      --dart-define="STAFF_VERSION=$staff_version" \
      --dart-define="SENTRY_ENVIRONMENT=$environment" \
      --dart-define="SENTRY_RELEASE=$sentry_release" \
      --dart-define="SENTRY_DIST=$sentry_dist" \
      --dart-define-from-file=".env.$env_define"
    ;;
esac

# Per app+environment branding (same script deploy_web.ps1 calls; PowerShell 7 is on the runner).
pwsh -NoProfile -File scripts/apply_web_branding.ps1 \
  -App "$app" -Environment "$environment" -RepoRoot "$PWD" -BuildDir "$PWD/build/web"

test -s build/web/index.html
test -s build/web/main.dart.js
echo "[build_web_ci] done: build/web"

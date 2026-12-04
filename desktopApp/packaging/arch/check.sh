#!/usr/bin/env bash
set -uo pipefail

root=$(cd "$(dirname "$0")/../../.." && pwd)
dir="$root/desktopApp/packaging/arch"
status=0

run() {
  local name=$1
  shift
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "skip $name: $1 is not installed"
    return
  fi
  if "$@"; then
    echo "ok   $name"
  else
    echo "FAIL $name"
    status=1
  fi
}

run "PKGBUILD parses" bash -n "$dir/PKGBUILD"
run "PKGBUILD shellcheck" shellcheck -s bash -e SC2034,SC2154,SC2148 "$dir/PKGBUILD"
run "source PKGBUILD parses" bash -n "$dir/source/PKGBUILD"
run "source PKGBUILD shellcheck" shellcheck -s bash -e SC2034,SC2154,SC2148 "$dir/source/PKGBUILD"
run "verify-libs shellcheck" shellcheck -s bash "$dir/verify-libs.sh"
run "desktop entry" desktop-file-validate "$dir/amber.desktop"
run "workflow" actionlint -ignore SC2012 "$root/.github/workflows/build-desktop.yml"

exit "$status"

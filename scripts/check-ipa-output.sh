#!/usr/bin/env bash
# Exercise the packaging CLI without compiling an app or requiring a simulator.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT
repo="$fixture/repo with spaces"
mkdir -p "$repo/scripts"
cp "$root/scripts/build-ipa.sh" "$repo/scripts/"
entry="$repo/scripts/build-ipa.sh"
name=Swipe-Gallery-iOS.ipa
cd "$fixture"

run_builder() {
  bash -c '
    xcodebuild() {
      local arg
      for arg in "$@"; do
        case "$arg" in SYMROOT=*) app="${arg#SYMROOT=}/Release-iphoneos/SwipeGallery.app";; esac
      done
      mkdir -p "$app"
      printf fixture > "$app/SwipeGallery"
      touch "$app/Info.plist"
    }
    lipo() { printf "%s\n" "${FIXTURE_ARCH:-arm64}"; }
    xcrun() { printf "platform IOS\n"; }
    function /usr/libexec/PlistBuddy { test -f "$3"; }
    ditto() {
      if [[ "$1" == -c ]]; then
        local payload="$5" artifact="$6"
        (cd "$(dirname "$payload")" && zip -qr "$artifact" "$(basename "$payload")")
      else
        cp -R "$1" "$2"
      fi
    }
    source "$0"
  ' "$entry" "$@"
}

check_success() {
  local where="$1" report
  shift
  report="$(run_builder "$@")"
  printf '%s\n' "$report" | grep -Fx "IPA: $where/$name"
  printf '%s\n' "$report" | grep -Fx "SHA-256: $where/$name.sha256"
  (cd "$where" && shasum -a 256 -c "$name.sha256")
  unzip -p "$where/$name" Payload/SwipeGallery.app/SwipeGallery | grep -Fx fixture
}

unset BUILD_DIR
check_success "$repo/build"
check_success "$repo/custom output" "custom output"
if report="$(FIXTURE_ARCH=x86_64 run_builder "custom output" 2>&1)"; then
  echo "Expected a non-arm64 fixture to fail" >&2
  exit 1
fi
if printf '%s\n' "$report" | grep -Eq '^(IPA|SHA-256): '; then
  echo "A failed build reported success" >&2
  exit 1
fi
(cd "$repo/custom output" && shasum -a 256 -c "$name.sha256")
echo "IPA output checks passed"

#!/bin/sh
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
root="$(dirname "$here")"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT INT TERM

sed '/^download_and_install || abort "Install Error!"$/d' "$root/install.sh" > "$work/installer.sh"

# shellcheck source=/dev/null
. "$work/installer.sh"

failures=0

fail() {
  failures=$((failures + 1))
  echo "FAIL $1"
  echo "  expected: $2"
  echo "  actual:   $3"
}

expect_arch() {
  # Called by the sourced installer, not from here, which shellcheck cannot see.
  # shellcheck disable=SC2329
  uname() { if [ "${1:-}" = '-m' ]; then printf '%s' "$machine"; else printf 'Linux'; fi; }
  machine="$1"
  actual="$(detect_arch || printf 'REFUSED')"
  [ "$actual" = "$2" ] || fail "uname -m=$1" "$2" "$actual"
}

expect_platform_on_linux() {
  # Both are called by the sourced installer, as above.
  # shellcheck disable=SC2329
  uname() { printf 'Linux'; }
  # shellcheck disable=SC2329
  is_android() { [ "$android" = 'yes' ]; }
  android="$1"
  actual="$(detect_platform)"
  [ "$actual" = "$2" ] || fail "linux, android=$1" "$2" "$actual"
}

expect_platform() {
  # shellcheck disable=SC2329
  uname() { printf '%s' "$mock_platform"; }
  mock_platform="$1"
  actual="$(detect_platform)"
  [ "$actual" = "$2" ] || fail "$1 platform" "$2" "$actual"
}

expect_built() {
  actual="$( (assert_target_is_built "$1" "$2" "$3" "${4:-$3.0.0}" && printf 'OK') 2>&1 || true )"
  [ "$actual" = 'OK' ] || fail "$1-$2 on v$3" 'OK' "$actual"
}

expect_not_built() {
  actual="$( (assert_target_is_built "$1" "$2" "$3" "${5:-$3.0.0}" && printf 'OK') 2>&1 || true )"
  case "$actual" in
    *"$4"*) ;;
    *) fail "$1-$2 on v$3" "mentions $4" "$actual" ;;
  esac
}

# Runs the installer up to the download and leaves in `actual` the package or
# release asset it asked for, or the message it refused the target with.
run_download() {
  actual="$(
    # shellcheck disable=SC2329
    detect_platform() { printf '%s' "$mock_platform"; }
    # shellcheck disable=SC2329
    detect_arch() { printf '%s' "$mock_arch"; }
    # shellcheck disable=SC2329
    is_glibc_compatible() { [ "$libc" = 'glibc' ]; }
    # shellcheck disable=SC2329
    ohai() { :; }
    # Stop before downloading or executing anything.
    # shellcheck disable=SC2329
    fetch_verified_package() { printf 'PACKAGE %s' "$1"; exit 0; }
    # Its stdout is redirected to the download destination, so it reports on
    # stderr.
    # shellcheck disable=SC2329
    download() { printf 'ASSET %s' "${1##*/}" >&2; exit 0; }
    mock_platform="$1"
    mock_arch="$2"
    libc="$3"
    PNPM_VERSION="$4" download_and_install 2>&1
  )" || true
}

expect_package() {
  run_download "$1" "$2" "$3" "${5:-12.0.0}"
  [ "$actual" = "PACKAGE $4" ] || fail "$1-$2 on $3" "PACKAGE $4" "$actual"
}

expect_no_package() {
  run_download "$1" "$2" "$3" "${5:-12.0.0}"
  case "$actual" in
    PACKAGE*) fail "$1-$2 on $3" "refused, mentioning $4" "$actual" ;;
    *"$4"*) ;;
    *) fail "$1-$2 on $3" "mentions $4" "$actual" ;;
  esac
}

expect_arch x86_64 x64
expect_arch aarch64 arm64
expect_arch riscv64 riscv64
expect_arch s390x s390x
expect_arch ppc64le ppc64
expect_arch loongarch64 loong64
expect_arch loong64 loong64
expect_arch ppc64 REFUSED
expect_arch i686 REFUSED
expect_arch mips REFUSED

expect_platform_on_linux yes android
expect_platform_on_linux no linux
expect_platform NetBSD netbsd

expect_built linux arm64 11
expect_built darwin x64 10
expect_built win32 arm64 11
expect_built linux x64 11
expect_built darwin arm64 10
expect_built win32 x64 11

expect_built freebsd x64 12
expect_built netbsd x64 12 12.19.0
expect_built linux ppc64 12
expect_built linux riscv64 12
expect_built linux s390x 12
expect_built linux loong64 12 12.23.0
expect_not_built freebsd x64 11 'pnpm 12 does'
expect_not_built netbsd x64 11 'pnpm 12 does'
expect_not_built netbsd x64 12 'pnpm 12.19.0 and newer' 12.18.0
expect_not_built netbsd x64 12 'pnpm 12.19.0 and newer' 12.19.0-rc.1
expect_built netbsd x64 12 12.20.0
expect_built netbsd x64 13 13.0.0
expect_not_built linux ppc64 11 'linux-ppc64'
expect_not_built linux riscv64 11 'linux-riscv64'
expect_not_built linux s390x 10 'linux-s390x'
expect_not_built linux loong64 11 'pnpm 12 does'
expect_not_built linux loong64 12 'pnpm 12.23.0 and newer' 12.22.0
expect_built android arm64 12
expect_built android x64 12
expect_not_built android arm64 11 'android-arm64'

for major in 10 11 12; do
  expect_not_built freebsd riscv64 "$major" 'does not provide a pre-built binary for freebsd-riscv64'
  expect_not_built freebsd arm64 "$major" 'does not provide a pre-built binary for freebsd-arm64'
  expect_not_built darwin ppc64 "$major" 'does not provide a pre-built binary for darwin-ppc64'
  expect_not_built win32 s390x "$major" 'does not provide a pre-built binary for win32-s390x'
  expect_not_built android riscv64 "$major" 'does not provide a pre-built binary for android-riscv64'
  expect_not_built openbsd x64 "$major" 'does not provide a pre-built binary for openbsd-x64'
  expect_not_built netbsd arm64 "$major" 'does not provide a pre-built binary for netbsd-arm64'
done

# Built against glibc only, so a musl host is refused before any download.
for arch in ppc64 riscv64 s390x; do
  expect_package linux "$arch" glibc "@pnpm/exe.linux-$arch"
  expect_no_package linux "$arch" musl "binary for linux-$arch on musl"
done
expect_package linux loong64 glibc '@pnpm/exe.linux-loong64' 12.23.0
expect_no_package linux loong64 musl 'binary for linux-loong64 on musl' 12.23.0
for libc in glibc musl; do
  expect_package freebsd x64 "$libc" '@pnpm/exe.freebsd-x64'
  expect_package netbsd x64 "$libc" '@pnpm/exe.netbsd-x64' 12.19.0
  expect_package android arm64 "$libc" '@pnpm/exe.android-arm64'
done
for arch in x64 arm64; do
  expect_package linux "$arch" glibc "@pnpm/exe.linux-$arch"
  expect_package linux "$arch" musl "@pnpm/exe.linux-$arch-musl"
done

expect_asset() {
  run_download linux "$1" "$2" "$3"
  [ "$actual" = "ASSET $4" ] || fail "linux-$1 on $2 on v$3" "ASSET $4" "$actual"
}

# Every v11 arm64 musl build crashes at startup, so it is refused before any
# download. The older and newer majors ship a working binary.
for version in 11.28.0 11.0.0 11.0.0-rc.1; do
  expect_no_package linux arm64 musl "pnpm v$version does not provide a working binary for arm64 musl Linux" "$version"
  run_download linux arm64 musl "$version"
  case "$actual" in
    *'npm install'*) fail "linux-arm64 on musl on v$version" 'no npm install hint' "$actual" ;;
  esac
  expect_no_package linux arm64 musl 'PNPM_VERSION=12' "$version"
done
expect_asset arm64 musl 10.33.0 pnpm-linuxstatic-arm64
expect_asset arm64 glibc 11.28.0 pnpm-linux-arm64.tar.gz
expect_asset x64 musl 11.28.0 pnpm-linux-x64-musl.tar.gz

if [ "$failures" -gt 0 ]; then
  echo "$failures case(s) failed"
  exit 1
fi
echo "all cases passed"

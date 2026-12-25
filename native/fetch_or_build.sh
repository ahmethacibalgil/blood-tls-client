#!/bin/sh
set -eu

VERSION="1.18.1"
COMMIT_SHA="9525980ec9f9f83d402aff06436a1e3db17e730a"
REPO="bogdanfinn/tls-client"
BASE_URL="https://github.com/${REPO}/releases/download/v${VERSION}"

DARWIN_ARM64_SHA256="5e607fffe854d67970886ae317c9edea2280565710ebb3f333be533ffb243ee6"
DARWIN_AMD64_SHA256="561a79679514b4ded5ad44dc4baa88002d0770c4d30179a7673c789efe81e08a"
LINUX_AMD64_SHA256="719ad7f9772d4a72572e4eb9c1aace289a13eaa9bf3862c32f5dce6222d5644f"
LINUX_ARM64_SHA256="9ee40f45a5336142948cc8c6a5a2f7805aaf95a975348e3faef104c90d8c5c15"

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
MODE="fetch"
DO_INSTALL=0

for arg in "$@"; do
  case "$arg" in
    fetch|build) MODE="$arg" ;;
    --install) DO_INSTALL=1 ;;
    -h|--help)
      echo "Usage: $0 [fetch|build] [--install]"
      exit 0
      ;;
    *)
      echo "unknown argument: $arg" >&2
      exit 2
      ;;
  esac
done

verify_sha256() {
  file="$1"
  expected="$2"
  if [ -z "$expected" ]; then
    echo "error: no pinned SHA-256 configured for $file (refusing unverified download)" >&2
    exit 1
  fi
  if command -v sha256sum >/dev/null 2>&1; then
    actual="$(sha256sum "$file" | awk '{print $1}')"
  else
    actual="$(shasum -a 256 "$file" | awk '{print $1}')"
  fi
  if [ "$actual" != "$expected" ]; then
    echo "sha256 mismatch for $file: expected $expected, got $actual" >&2
    exit 1
  fi
}

patch_macos_dylib() {
  dylib="$1"
  install_name_tool -id @rpath/libtls-client.dylib "$dylib"
  codesign --force --sign - "$dylib"
}

atomic_install_copy() {
  src="$1"
  dir="$2"
  name="$3"
  tmp_inst="$(mktemp "${dir}/.${name}.XXXXXX")"
  cp -p "$src" "$tmp_inst"
  chmod 0755 "$tmp_inst"
  mv -f "$tmp_inst" "${dir}/${name}"
}

detect_platform() {
  os="$(uname -s)"
  arch="$(uname -m)"
  case "${os}:${arch}" in
    Darwin:arm64)
      ASSET="tls-client-darwin-arm64-${VERSION}.dylib"
      OUT="libtls-client.dylib"
      EXPECTED_SHA256="$DARWIN_ARM64_SHA256"
      ;;
    Darwin:x86_64)
      ASSET="tls-client-darwin-amd64-${VERSION}.dylib"
      OUT="libtls-client.dylib"
      EXPECTED_SHA256="$DARWIN_AMD64_SHA256"
      ;;
    Linux:x86_64)
      ASSET="tls-client-linux-ubuntu-amd64-${VERSION}.so"
      OUT="libtls-client.so"
      EXPECTED_SHA256="$LINUX_AMD64_SHA256"
      ;;
    Linux:aarch64|Linux:arm64)
      ASSET="tls-client-linux-arm64-${VERSION}.so"
      OUT="libtls-client.so"
      EXPECTED_SHA256="$LINUX_ARM64_SHA256"
      ;;
    *)
      echo "unsupported platform: ${os} ${arch}" >&2
      exit 1
      ;;
  esac
}

detect_platform
DEST="${SCRIPT_DIR}/${OUT}"

if [ "$MODE" = "fetch" ]; then
  tmp="$(mktemp "${SCRIPT_DIR}/.tls-client.XXXXXX")"
  trap 'rm -f "$tmp"' EXIT
  echo "Downloading ${BASE_URL}/${ASSET}"
  curl -fsSL --proto '=https' --tlsv1.2 "${BASE_URL}/${ASSET}" -o "$tmp"
  verify_sha256 "$tmp" "$EXPECTED_SHA256"
  chmod 0755 "$tmp"
  if [ "$(uname -s)" = "Darwin" ]; then
    patch_macos_dylib "$tmp"
  fi
  mv -f "$tmp" "$DEST"
  trap - EXIT
else
  if ! command -v go >/dev/null 2>&1; then
    echo "go is required for build mode" >&2
    exit 1
  fi
  tmp_dir="$(mktemp -d "${SCRIPT_DIR}/.build.XXXXXX")"
  trap 'rm -rf "$tmp_dir"' EXIT
  echo "Cloning ${REPO} v${VERSION}"
  git clone --depth 1 --branch "v${VERSION}" "https://github.com/${REPO}.git" "$tmp_dir/src"
  actual_sha="$(git -C "$tmp_dir/src" rev-parse HEAD)"
  if [ "$actual_sha" != "$COMMIT_SHA" ]; then
    echo "commit SHA mismatch for v${VERSION}: expected ${COMMIT_SHA}, got ${actual_sha}" >&2
    exit 1
  fi
  tmp_out="${tmp_dir}/${OUT}"
  (
    cd "$tmp_dir/src/cffi_dist"
    CGO_ENABLED=1 go build -mod=readonly -buildmode=c-shared -o "$tmp_out" .
  )
  chmod 0755 "$tmp_out"
  if [ "$(uname -s)" = "Darwin" ]; then
    patch_macos_dylib "$tmp_out"
  fi
  mv -f "$tmp_out" "$DEST"
  rm -rf "$tmp_dir"
  trap - EXIT
fi

echo "Ready: ${DEST}"

if [ "$DO_INSTALL" -eq 1 ]; then
  if [ "$(uname -s)" = "Darwin" ]; then
    if [ -d /opt/homebrew/lib ] && [ -w /opt/homebrew/lib ]; then
      atomic_install_copy "$DEST" /opt/homebrew/lib libtls-client.dylib
      echo "Installed: /opt/homebrew/lib/libtls-client.dylib"
    elif [ -d /usr/local/lib ] && [ -w /usr/local/lib ]; then
      atomic_install_copy "$DEST" /usr/local/lib libtls-client.dylib
      echo "Installed: /usr/local/lib/libtls-client.dylib"
    else
      echo "Run: sudo install -m 0755 ${DEST} /usr/local/lib/libtls-client.dylib" >&2
      exit 1
    fi
  else
    if [ -d /usr/local/lib ] && [ -w /usr/local/lib ]; then
      atomic_install_copy "$DEST" /usr/local/lib libtls-client.so
      echo "Installed: /usr/local/lib/libtls-client.so"
      if command -v ldconfig >/dev/null 2>&1; then
        ldconfig 2>/dev/null || echo "Note: run 'sudo ldconfig' to refresh the linker cache." >&2
      fi
    else
      echo "Linux: /usr/local/lib is not writable. Run:" >&2
      echo "  sudo install -m 0755 ${DEST} /usr/local/lib/libtls-client.so && sudo ldconfig" >&2
      exit 1
    fi
  fi
fi

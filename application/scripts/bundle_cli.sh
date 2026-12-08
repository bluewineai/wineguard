#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_ROOT="$(cd "${APP_DIR}/.." && pwd)"
CLI_DIR="${REPO_ROOT}/cli"

TARGET=""
OUT_PATH=""
XCODE_MODE=0
VERSION="${WINEGUARD_CLI_VERSION:-}"

usage() {
  cat <<'EOF'
Usage: bundle_cli.sh [--target <os-arch>] [--out <path>] [--xcode]

Targets:
  darwin-arm64
  darwin-amd64
  darwin-universal
  linux-amd64
  linux-arm64
  windows-amd64
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target)
      TARGET="$2"
      shift 2
      ;;
    --out)
      OUT_PATH="$2"
      shift 2
      ;;
    --xcode)
      XCODE_MODE=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

detect_host_target() {
  local os arch
  os="$(uname -s | tr '[:upper:]' '[:lower:]')"
  arch="$(uname -m)"
  case "${os}" in
    darwin) os="darwin" ;;
    linux) os="linux" ;;
    mingw*|msys*|cygwin*) os="windows" ;;
    *)
      echo "Unsupported host OS: ${os}" >&2
      exit 1
      ;;
  esac
  case "${arch}" in
    arm64|aarch64) arch="arm64" ;;
    x86_64|amd64) arch="amd64" ;;
    *)
      echo "Unsupported host arch: ${arch}" >&2
      exit 1
      ;;
  esac
  echo "${os}-${arch}"
}

if [[ "${XCODE_MODE}" -eq 1 ]]; then
  if [[ -z "${TARGET}" ]]; then
    if [[ "${ARCHS:-}" == *"arm64"* && "${ARCHS:-}" == *"x86_64"* && "${ONLY_ACTIVE_ARCH:-NO}" != "YES" ]]; then
      TARGET="darwin-universal"
    elif [[ "${CURRENT_ARCH:-}" == "x86_64" || "${NATIVE_ARCH_ACTUAL:-}" == "x86_64" ]]; then
      TARGET="darwin-amd64"
    else
      TARGET="$(detect_host_target)"
    fi
  fi
  if [[ -z "${OUT_PATH}" ]]; then
    OUT_PATH="${BUILT_PRODUCTS_DIR}/${CONTENTS_FOLDER_PATH}/Helpers/wineguard"
  fi
fi

if [[ -z "${TARGET}" ]]; then
  TARGET="$(detect_host_target)"
fi

if [[ -z "${OUT_PATH}" ]]; then
  case "${TARGET}" in
    darwin-*) OUT_PATH="${APP_DIR}/macos/Runner/wineguard" ;;
    linux-*) OUT_PATH="${APP_DIR}/linux/bin/wineguard" ;;
    windows-*) OUT_PATH="${APP_DIR}/windows/runner/bin/wineguard.exe" ;;
    *)
      echo "Unsupported target: ${TARGET}" >&2
      exit 1
      ;;
  esac
fi

mkdir -p "$(dirname "${OUT_PATH}")"

build_single() {
  local goos="$1"
  local goarch="$2"
  local dest="$3"
  local ldflags="-s -w"
  if [[ -n "${VERSION}" ]]; then
    ldflags="${ldflags} -X main.version=${VERSION}"
  fi
  echo "[bundle_cli] Building wineguard (${goos}/${goarch}) -> ${dest}"
  (
    cd "${CLI_DIR}"
    CGO_ENABLED=0 GOOS="${goos}" GOARCH="${goarch}" \
      go build -trimpath -ldflags="${ldflags}" -o "${dest}" ./cmd/wineguard
  )
}

if command -v go >/dev/null 2>&1 && [[ -f "${CLI_DIR}/go.mod" ]]; then
  case "${TARGET}" in
    darwin-universal)
      TMP_DIR="$(mktemp -d)"
      trap 'rm -rf "${TMP_DIR}"' EXIT
      build_single darwin arm64 "${TMP_DIR}/wineguard-arm64"
      build_single darwin amd64 "${TMP_DIR}/wineguard-amd64"
      lipo -create -output "${OUT_PATH}" "${TMP_DIR}/wineguard-arm64" "${TMP_DIR}/wineguard-amd64"
      ;;
    *-*)
      GOOS="${TARGET%%-*}"
      GOARCH="${TARGET#*-}"
      build_single "${GOOS}" "${GOARCH}" "${OUT_PATH}"
      ;;
    *)
      echo "Invalid target format: ${TARGET}" >&2
      exit 1
      ;;
  esac
elif [[ "${XCODE_MODE}" -eq 1 && -x "${SRCROOT}/wineguard" ]]; then
  echo "[bundle_cli] Go toolchain unavailable; copying prebuilt ${SRCROOT}/wineguard"
  cp -f "${SRCROOT}/wineguard" "${OUT_PATH}"
else
  echo "Error: Go toolchain not found in PATH and no prebuilt CLI binary available." >&2
  exit 1
fi

if [[ "${TARGET}" != windows-* ]]; then
  chmod 0755 "${OUT_PATH}"
fi

# In Xcode builds, sign alongside the app bundle identity (or ad-hoc fallback).
if [[ "${TARGET}" == darwin-* ]] && command -v codesign >/dev/null 2>&1; then
  SIGN_ID="${EXPANDED_CODE_SIGN_IDENTITY:-${CODE_SIGN_IDENTITY:--}}"
  if [[ -z "${SIGN_ID}" ]]; then
    SIGN_ID="-"
  fi
  codesign --force --sign "${SIGN_ID}" --timestamp=none "${OUT_PATH}" 2>/dev/null || \
    codesign --force --sign - --timestamp=none "${OUT_PATH}"
fi

# Mirror into macos/Runner/wineguard when running in non-Xcode macOS build so Xcode Copy Files stays fresh.
if [[ "${XCODE_MODE}" -eq 0 && "${TARGET}" == darwin-* && "${OUT_PATH}" != "${APP_DIR}/macos/Runner/wineguard" ]]; then
  cp -f "${OUT_PATH}" "${APP_DIR}/macos/Runner/wineguard"
  chmod 0755 "${APP_DIR}/macos/Runner/wineguard"
fi

echo "[bundle_cli] Ready: ${OUT_PATH}"

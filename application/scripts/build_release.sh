#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

PLATFORM=""
ENV_NAME="production"
API_URL="${WINEGUARD_API_URL:-https://api.wineguard.dev}"
PORTAL_URL="${WINEGUARD_PORTAL_URL:-https://wineguard.dev}"
CHANNEL="${WINEGUARD_UPDATE_CHANNEL:-stable}"
DART_DEFINE_FILE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --platform)
      PLATFORM="$2"
      shift 2
      ;;
    --env)
      ENV_NAME="$2"
      shift 2
      ;;
    --api-url)
      API_URL="$2"
      shift 2
      ;;
    --portal-url)
      PORTAL_URL="$2"
      shift 2
      ;;
    --channel)
      CHANNEL="$2"
      shift 2
      ;;
    --dart-define-from-file)
      DART_DEFINE_FILE="$2"
      shift 2
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

if [[ -z "${PLATFORM}" ]]; then
  case "$(uname -s)" in
    Darwin) PLATFORM="macos" ;;
    Linux) PLATFORM="linux" ;;
    *)
      echo "Specify --platform macos|linux|windows" >&2
      exit 1
      ;;
  esac
fi

echo "[build_release] Bundling embedded wineguard CLI binary..."
if [[ "${PLATFORM}" == "macos" ]]; then
  "${SCRIPT_DIR}/bundle_cli.sh"
elif [[ "${PLATFORM}" == "linux" ]]; then
  "${SCRIPT_DIR}/bundle_cli.sh"
fi

SYMBOLS_DIR="${APP_DIR}/build/symbols/${PLATFORM}"
mkdir -p "${SYMBOLS_DIR}"

FLUTTER_ARGS=(
  build "${PLATFORM}"
  --release
  --obfuscate
  --split-debug-info="${SYMBOLS_DIR}"
  --dart-define="WINEGUARD_ENV=${ENV_NAME}"
  --dart-define="WINEGUARD_API_URL=${API_URL}"
  --dart-define="WINEGUARD_PORTAL_URL=${PORTAL_URL}"
  --dart-define="WINEGUARD_UPDATE_CHANNEL=${CHANNEL}"
)

if [[ -n "${DART_DEFINE_FILE}" ]]; then
  FLUTTER_ARGS+=(--dart-define-from-file="${DART_DEFINE_FILE}")
fi

echo "[build_release] Running flutter ${FLUTTER_ARGS[*]}"
(
  cd "${APP_DIR}"
  flutter "${FLUTTER_ARGS[@]}"
)

echo "[build_release] Complete. Obfuscation debug symbols saved under ${SYMBOLS_DIR}"

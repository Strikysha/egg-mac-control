#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="EggControl"
APP_DIR="${ROOT}/build/${APP_NAME}.app"
INSTALL_DIR="/Applications/${APP_NAME}.app"
BUNDLE_ID="io.github.strikysha.${APP_NAME}"
ARCH="${ARCH:-$(uname -m)}"

rm -rf "${APP_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources"

# Generate AppIcon.icns only when missing or source script is newer
ICON_OUT="${APP_DIR}/Contents/Resources/AppIcon.icns"
ICON_CACHE="${ROOT}/build/AppIcon.icns"
if [[ ! -f "${ICON_CACHE}" || "${ROOT}/scripts/generate_icon.swift" -nt "${ICON_CACHE}" ]]; then
  ICONSET="${ROOT}/build/AppIcon.iconset"
  ICON_PNG="${ROOT}/build/AppIcon-1024.png"
  mkdir -p "${ICONSET}"
  swift "${ROOT}/scripts/generate_icon.swift" "${ICON_PNG}"
  for sz in 16 32 128 256 512; do
    sips -z "${sz}" "${sz}" "${ICON_PNG}" --out "${ICONSET}/icon_${sz}x${sz}.png" >/dev/null
    double=$((sz * 2))
    sips -z "${double}" "${double}" "${ICON_PNG}" --out "${ICONSET}/icon_${sz}x${sz}@2x.png" >/dev/null
  done
  iconutil -c icns "${ICONSET}" -o "${ICON_CACHE}"
fi
cp "${ICON_CACHE}" "${ICON_OUT}"

# Build Swift binary (set ARCH=universal for arm64 + x86_64)
build_slice() {
  local slice_arch="$1"
  local out="$2"
  swiftc -O -warnings-as-errors \
    -target "${slice_arch}-apple-macosx14.0" \
    -framework AppKit \
    -framework SwiftUI \
    -framework Combine \
    -framework IOKit \
    -framework UserNotifications \
    -framework ServiceManagement \
    -o "${out}" \
    "${ROOT}/Sources/L10n.swift" \
    "${ROOT}/Sources/EggProtocol.swift" \
    "${ROOT}/Sources/HIDReader.swift" \
    "${ROOT}/Sources/AppState.swift" \
    "${ROOT}/Sources/Views.swift" \
    "${ROOT}/Sources/main.swift"
}

if [[ "${ARCH}" == "universal" ]]; then
  build_slice arm64 "${ROOT}/build/${APP_NAME}-arm64"
  build_slice x86_64 "${ROOT}/build/${APP_NAME}-x86_64"
  lipo -create -output "${APP_DIR}/Contents/MacOS/${APP_NAME}" \
    "${ROOT}/build/${APP_NAME}-arm64" "${ROOT}/build/${APP_NAME}-x86_64"
else
  build_slice "${ARCH}" "${APP_DIR}/Contents/MacOS/${APP_NAME}"
fi

cp "${ROOT}/Info.plist" "${APP_DIR}/Contents/Info.plist"

# Prefer a persistent local signing identity so TCC Input Monitoring survives rebuilds.
SIGN_IDENTITY="${EGG_SIGN_IDENTITY:-}"
if [[ -z "${SIGN_IDENTITY}" ]]; then
  IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  for candidate in "EggControl Local Signing" "XM2wBatteryTray Local Signing"; do
    if grep -qF "\"${candidate}\"" <<< "${IDENTITIES}"; then
      SIGN_IDENTITY="${candidate}"
      break
    fi
  done
fi

SIGN_ARGS=(--force --identifier "${BUNDLE_ID}")
if [[ "${RELEASE_SIGN:-0}" == "1" ]]; then
  SIGN_ARGS+=(--options runtime)
fi

if [[ -n "${SIGN_IDENTITY}" ]]; then
  echo "Signing with: ${SIGN_IDENTITY}"
  codesign "${SIGN_ARGS[@]}" --sign "${SIGN_IDENTITY}" "${APP_DIR}"
else
  echo "Signing with ad-hoc identity (set EGG_SIGN_IDENTITY to keep Input Monitoring across rebuilds)"
  codesign "${SIGN_ARGS[@]}" --sign - "${APP_DIR}"
fi

"${APP_DIR}/Contents/MacOS/${APP_NAME}" --self-test

if [[ "${1:-}" == "--install" ]]; then
  pkill -x "${APP_NAME}" >/dev/null 2>&1 || true
  sleep 0.3
  rm -rf "${INSTALL_DIR}"
  cp -R "${APP_DIR}" "${INSTALL_DIR}"
  codesign --verify --deep --strict "${INSTALL_DIR}"
  echo "Installed: ${INSTALL_DIR}"
else
  echo "Built: ${APP_DIR}"
fi

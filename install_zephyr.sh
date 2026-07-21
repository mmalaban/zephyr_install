#!/usr/bin/env bash
#
# Targeted Zephyr RTOS environment installer for Debian-family systems.

set -euo pipefail

SCRIPT_NAME="$(basename "$0")"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

DEFAULT_INSTALL_ROOT="${HOME}/Tools/zephyr"
DEFAULT_ZEPHYR_VERSION="v4.3.0"
DEFAULT_PYTHON_BIN="python3"

INSTALL_ROOT="${DEFAULT_INSTALL_ROOT}"
ZEPHYR_VERSION="${DEFAULT_ZEPHYR_VERSION}"
PYTHON_BIN_NAME="${DEFAULT_PYTHON_BIN}"
MCU_TYPE=""
SKIP_APT=0
INSTALL_ROOT_SET=0

VENV_DIR=""
WORKSPACE_DIR=""
ZEPHYR_DIR=""
WEST_BIN=""
VENV_PYTHON_BIN=""
PIP_BIN=""
TARGET_PROFILE_FILE=""
TARGET_NAME=""
TARGET_TOOLCHAIN_VARIANT=""
TARGET_BOARD_EXAMPLE=""
TARGET_MODULES=()
TARGET_SDK_TOOLCHAINS=()
TARGET_NEEDS_ESPRESSIF=0

usage() {
  cat <<EOF
Usage: ${SCRIPT_NAME} --mcu <type> [options]

Install a minimal Zephyr environment for one MCU family. The installer fetches
only that family's Zephyr HAL modules and installs only its required toolchain.

Supported MCU types:
  stm32                 STM32 Cortex-M devices
  raspberrypi-pico      Raspberry Pi Pico / RP2040
  raspberrypi-4         Raspberry Pi 4 Model B (AArch64)
  raspberrypi-5         Raspberry Pi 5 (AArch64)
  xiao-esp32c3          Seeed XIAO ESP32-C3 (RISC-V)
  xiao-esp32c6          Seeed XIAO ESP32-C6 (RISC-V)
  xiao-esp32s3          Seeed XIAO ESP32-S3 (Xtensa)
  xiao-esp32            All supported XIAO ESP32 variants above

Aliases: pico, rp2040, rpi-pico, rpi-4b, rpi-5, esp32, xaio-esp32*, and xiao-esp32-*.

Options:
  -m, --mcu <type>              Required MCU family or board type
  -zv, --zephyr-version <ref>   Zephyr git tag/branch/ref (default: ${DEFAULT_ZEPHYR_VERSION})
  -ir, --install-root <path>    Installation root; skips the prompt
  -pb, --python-bin <python>    Python for the venv (default: ${DEFAULT_PYTHON_BIN})
  --skip-apt                    Skip APT package installation
  --list-targets                Print supported MCU types and exit
  -h, --help                    Show this help text

Notes:
  - ESP32 profiles install Espressif's toolchain with 'west espressif install'
    and fetch the required RF blobs. They do not install an unrelated SDK GCC.
  - This script does not modify shell startup files or run 'west zephyr-export'.
EOF
}

log() { printf '[%s] %s\n' "${SCRIPT_NAME}" "$*"; }
die() { printf '[%s] ERROR: %s\n' "${SCRIPT_NAME}" "$*" >&2; exit 1; }
require_command() { command -v "$1" >/dev/null 2>&1 || die "Required command not found: $1"; }

trim() {
  local value="$1"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  printf '%s' "${value}"
}

list_targets() {
  cat <<'EOF'
stm32             modules: hal_stm32 cmsis; SDK: arm-zephyr-eabi
raspberrypi-pico  modules: hal_rpi_pico; SDK: arm-zephyr-eabi
raspberrypi-4     modules: none (Zephyr core); SDK: aarch64-zephyr-elf
raspberrypi-5     modules: none (Zephyr core); SDK: aarch64-zephyr-elf
xiao-esp32c3     modules: hal_espressif; Espressif RISC-V toolchain + RF blobs
xiao-esp32c6     modules: hal_espressif; Espressif RISC-V toolchain + RF blobs
xiao-esp32s3     modules: hal_espressif; Espressif Xtensa toolchain + RF blobs
xiao-esp32       modules: hal_espressif; toolchains for C3, C6, and S3 + RF blobs
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -m|--mcu) [[ $# -ge 2 ]] || die "Missing value for $1"; MCU_TYPE="$2"; shift 2 ;;
    -zv|--zephyr-version) [[ $# -ge 2 ]] || die "Missing value for $1"; ZEPHYR_VERSION="$2"; shift 2 ;;
    -ir|--install-root) [[ $# -ge 2 ]] || die "Missing value for $1"; INSTALL_ROOT="$2"; INSTALL_ROOT_SET=1; shift 2 ;;
    -pb|--python-bin) [[ $# -ge 2 ]] || die "Missing value for $1"; PYTHON_BIN_NAME="$2"; shift 2 ;;
    --skip-apt|--skip-dnf) SKIP_APT=1; shift ;;
    --list-targets) list_targets; exit 0 ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

select_target() {
  local normalized
  normalized="$(printf '%s' "${MCU_TYPE}" | tr '[:upper:]' '[:lower:]' | tr '_' '-')"

  case "${normalized}" in
    stm32|stm32-*)
      TARGET_NAME="stm32"
      TARGET_MODULES=(hal_stm32 cmsis)
      TARGET_SDK_TOOLCHAINS=(arm-zephyr-eabi)
      TARGET_TOOLCHAIN_VARIANT="zephyr"
      TARGET_BOARD_EXAMPLE="nucleo_g071rb"
      ;;
    raspberrypi-pico|raspberry-pi-pico|rpi-pico|pico|rp2040)
      TARGET_NAME="raspberrypi-pico"
      TARGET_MODULES=(hal_rpi_pico)
      TARGET_SDK_TOOLCHAINS=(arm-zephyr-eabi)
      TARGET_TOOLCHAIN_VARIANT="zephyr"
      TARGET_BOARD_EXAMPLE="rpi_pico"
      ;;
    raspberrypi-4|raspberry-pi-4|raspberrypi4|raspberry-pi-4b|rpi-4|rpi-4b|rpi4|rpi4b)
      TARGET_NAME="raspberrypi-4"
      TARGET_MODULES=()
      TARGET_SDK_TOOLCHAINS=(aarch64-zephyr-elf)
      TARGET_TOOLCHAIN_VARIANT="zephyr"
      TARGET_BOARD_EXAMPLE="rpi_4b"
      ;;
    raspberrypi-5|raspberry-pi-5|raspberrypi5|rpi-5|rpi5)
      TARGET_NAME="raspberrypi-5"
      TARGET_MODULES=()
      TARGET_SDK_TOOLCHAINS=(aarch64-zephyr-elf)
      TARGET_TOOLCHAIN_VARIANT="zephyr"
      TARGET_BOARD_EXAMPLE="rpi_5"
      ;;
    xiao-esp32c3|xiao-esp32-c3|xaio-esp32c3|xaio-esp32-c3)
      TARGET_NAME="xiao-esp32c3"
      TARGET_MODULES=(hal_espressif)
      TARGET_TOOLCHAIN_VARIANT="espressif"
      TARGET_BOARD_EXAMPLE="xiao_esp32c3"
      TARGET_NEEDS_ESPRESSIF=1
      ;;
    xiao-esp32c6|xiao-esp32-c6|xaio-esp32c6|xaio-esp32-c6)
      TARGET_NAME="xiao-esp32c6"
      TARGET_MODULES=(hal_espressif)
      TARGET_TOOLCHAIN_VARIANT="espressif"
      TARGET_BOARD_EXAMPLE="xiao_esp32c6"
      TARGET_NEEDS_ESPRESSIF=1
      ;;
    xiao-esp32s3|xiao-esp32-s3|xaio-esp32s3|xaio-esp32-s3)
      TARGET_NAME="xiao-esp32s3"
      TARGET_MODULES=(hal_espressif)
      TARGET_TOOLCHAIN_VARIANT="espressif"
      TARGET_BOARD_EXAMPLE="xiao_esp32s3"
      TARGET_NEEDS_ESPRESSIF=1
      ;;
    xiao-esp32|xaio-esp32|esp32)
      TARGET_NAME="xiao-esp32"
      TARGET_MODULES=(hal_espressif)
      TARGET_TOOLCHAIN_VARIANT="espressif"
      TARGET_BOARD_EXAMPLE="xiao_esp32c3"
      TARGET_NEEDS_ESPRESSIF=1
      ;;
    *)
      die "Unsupported MCU type '${MCU_TYPE}'. Run '${SCRIPT_NAME} --list-targets' for supported values."
      ;;
  esac
}

resolve_paths() {
  INSTALL_ROOT="$(realpath -m "${INSTALL_ROOT}")"
  VENV_DIR="${INSTALL_ROOT}/.venv"
  WORKSPACE_DIR="${INSTALL_ROOT}/zephyrproject"
  ZEPHYR_DIR="${WORKSPACE_DIR}/zephyr"
  WEST_BIN="${VENV_DIR}/bin/west"
  VENV_PYTHON_BIN="${VENV_DIR}/bin/python"
  PIP_BIN="${VENV_DIR}/bin/pip"
  TARGET_PROFILE_FILE="${INSTALL_ROOT}/zephyr-target.env"
}

prompt_install_root() {
  local input
  printf '\nWhere should Zephyr be installed?\nPress Enter to accept the default.\nInstall root [%s]: ' "${DEFAULT_INSTALL_ROOT}"
  read -r input
  input="$(trim "${input}")"
  [[ -z "${input}" ]] || INSTALL_ROOT="${input}"
}

install_apt_packages() {
  log "Refreshing APT package metadata"
  sudo apt-get update
  log "Installing Debian packages required by Zephyr"
  sudo apt-get install -y --no-install-recommends \
    build-essential \
    git cmake ninja-build gperf ccache device-tree-compiler wget \
    python3 python3-venv python3-pip python3-setuptools python3-wheel python3-dev \
    pkg-config libusb-1.0-0-dev libudev-dev \
    xz-utils file
}

create_virtualenv() {
  mkdir -p "${INSTALL_ROOT}"
  require_command "${PYTHON_BIN_NAME}"
  if [[ ! -x "${VENV_PYTHON_BIN}" ]]; then
    log "Creating Python virtual environment at ${VENV_DIR}"
    "${PYTHON_BIN_NAME}" -m venv "${VENV_DIR}"
  fi
  [[ -x "${PIP_BIN}" ]] || die "pip is not available in ${VENV_DIR}; remove that venv and retry."
  log "Installing west"
  "${PIP_BIN}" install --upgrade pip west
}

init_or_update_workspace() {
  mkdir -p "${INSTALL_ROOT}"
  if [[ ! -d "${WORKSPACE_DIR}/.west" ]]; then
    log "Initializing west workspace at ${WORKSPACE_DIR}"
    "${WEST_BIN}" init -m https://github.com/zephyrproject-rtos/zephyr --mr "${ZEPHYR_VERSION}" "${WORKSPACE_DIR}"
  fi
  [[ -d "${ZEPHYR_DIR}/.git" ]] || die "Expected Zephyr repository at ${ZEPHYR_DIR}"
  log "Fetching Zephyr ref ${ZEPHYR_VERSION}"
  git -C "${ZEPHYR_DIR}" fetch --tags origin
  git -C "${ZEPHYR_DIR}" checkout "${ZEPHYR_VERSION}"
  if [[ ${#TARGET_MODULES[@]} -gt 0 ]]; then
    log "Fetching target modules: ${TARGET_MODULES[*]}"
    (cd "${WORKSPACE_DIR}" && "${WEST_BIN}" update "${TARGET_MODULES[@]}")
  else
    log "No external west modules are required for ${TARGET_NAME}"
  fi
}

install_python_requirements() {
  log "Installing Zephyr Python requirements"
  (cd "${WORKSPACE_DIR}" && "${WEST_BIN}" packages pip --install)
}

install_target_tools() {
  local sdk_version
  if [[ "${TARGET_NEEDS_ESPRESSIF}" -eq 1 ]]; then
    log "Installing Espressif tools for ${TARGET_NAME}"
    (cd "${WORKSPACE_DIR}" && "${WEST_BIN}" espressif install)
    log "Fetching Espressif RF blobs"
    (cd "${WORKSPACE_DIR}" && "${WEST_BIN}" blobs fetch hal_espressif)
    return
  fi

  [[ -f "${ZEPHYR_DIR}/SDK_VERSION" ]] || die "Unable to find ${ZEPHYR_DIR}/SDK_VERSION"
  sdk_version="$(trim "$(<"${ZEPHYR_DIR}/SDK_VERSION")")"
  log "Installing Zephyr SDK ${sdk_version}: ${TARGET_SDK_TOOLCHAINS[*]}"
  (cd "${ZEPHYR_DIR}" && "${WEST_BIN}" sdk install --version "${sdk_version}" --install-base "${INSTALL_ROOT}" --toolchains "${TARGET_SDK_TOOLCHAINS[@]}")
}

write_target_profile() {
  cat > "${TARGET_PROFILE_FILE}" <<EOF
# Generated by ${SCRIPT_NAME}; source zephyr-env.sh to load this profile.
ZEPHYR_INSTALL_MCU="${TARGET_NAME}"
ZEPHYR_TARGET_TOOLCHAIN_VARIANT="${TARGET_TOOLCHAIN_VARIANT}"
ZEPHYR_TARGET_BOARD="${TARGET_BOARD_EXAMPLE}"
EOF
}

update_zephyr_env() {
  local env_file="${SCRIPT_DIR}/zephyr-env.sh"
  [[ -f "${env_file}" ]] || { log "zephyr-env.sh not found; set ZEPHYR_TOOLS_ROOT=${INSTALL_ROOT} manually."; return; }
  log "Updating ZEPHYR_TOOLS_ROOT in ${env_file}"
  sed -i -E "s|^ZEPHYR_TOOLS_ROOT=.*|ZEPHYR_TOOLS_ROOT=\"\${ZEPHYR_TOOLS_ROOT:-${INSTALL_ROOT}}\"|" "${env_file}"
}

summarize() {
  cat <<EOF

Install completed for ${TARGET_NAME}.

Workspace:  ${WORKSPACE_DIR}
Zephyr:     ${ZEPHYR_DIR}
Profile:    ${TARGET_PROFILE_FILE}
Board:      ${TARGET_BOARD_EXAMPLE}
Modules:    ${TARGET_MODULES[*]}
Toolchain:  ${TARGET_TOOLCHAIN_VARIANT}

Next steps:
  source ${SCRIPT_DIR}/zephyr-env.sh
  west build -b ${TARGET_BOARD_EXAMPLE} samples/hello_world
EOF
}

main() {
  [[ -n "${MCU_TYPE}" ]] || die "--mcu is required. Run '${SCRIPT_NAME} --list-targets' for supported values."
  select_target
  require_command sudo
  require_command apt-get
  require_command git
  if [[ -r /etc/os-release ]]; then
    . /etc/os-release
    [[ "${ID:-}" == "debian" || "${ID_LIKE:-}" == *debian* ]] \
      || die "A Debian-family OS is required; detected '${ID:-unknown}'."
  fi
  [[ "${INSTALL_ROOT_SET}" -eq 1 ]] || prompt_install_root
  resolve_paths
  log "Target: ${TARGET_NAME}; install root: ${INSTALL_ROOT}"
  [[ "${SKIP_APT}" -eq 1 ]] || install_apt_packages
  create_virtualenv
  init_or_update_workspace
  install_python_requirements
  install_target_tools
  write_target_profile
  update_zephyr_env
  summarize
}

main "$@"

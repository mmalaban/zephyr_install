#!/usr/bin/env bash

set -euo pipefail

SCRIPT_NAME="$(basename "$0")"
DEFAULT_INSTALL_ROOT="/home/${USER}/Tools/zephyr"
DEFAULT_ZEPHYR_VERSION="v4.3.0"
DEFAULT_PYTHON_BIN="python3.13"
DEFAULT_OS_TYPE="auto"

INSTALL_ROOT="${DEFAULT_INSTALL_ROOT}"
ZEPHYR_VERSION="${DEFAULT_ZEPHYR_VERSION}"
PYTHON_BIN_NAME="${DEFAULT_PYTHON_BIN}"
OS_TYPE="${DEFAULT_OS_TYPE}"
SKIP_DNF=0
SKIP_APT=0

usage() {
  cat <<EOF
Usage: ${SCRIPT_NAME} [options]

Install Zephyr RTOS and its toolchain workspace under /home/${USER}/Tools/zephyr by default.

Options:
  -zv, --zephyr-version <ref>  Zephyr git tag/branch/ref to install (default: ${DEFAULT_ZEPHYR_VERSION})
  -ir, --install-root <path>   Installation root (default: ${DEFAULT_INSTALL_ROOT})
  -pb, --python-bin <python>   Python executable for the venv (default: ${DEFAULT_PYTHON_BIN})
  --os-type <os>               Target OS type (fedora|ubuntu, default: auto-detect)
  --skip-dnf                   Skip Fedora package installation
  --skip-apt                   Skip Ubuntu package installation
  -h, --help                   Show this help text

Notes:
  - This script does not export environment variables into shell startup files.
  - west is installed only inside the local uv virtual environment.
  - The Zephyr CMake package is not exported with 'west zephyr-export'.
EOF
}

log() {
  printf '[%s] %s\n' "${SCRIPT_NAME}" "$*"
}

die() {
  printf '[%s] ERROR: %s\n' "${SCRIPT_NAME}" "$*" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || die "Required command not found: $1"
}

detect_os() {
  local detected_id="unknown"
  
  if [[ -r /etc/os-release ]]; then
    . /etc/os-release
    detected_id="${ID:-unknown}"
  fi
  
  case "${detected_id}" in
    fedora)
      OS_TYPE="fedora"
      log "Detected OS: Fedora"
      ;;
    ubuntu)
      OS_TYPE="ubuntu"
      log "Detected OS: Ubuntu"
      ;;
    *)
      if [[ "${OS_TYPE}" != "auto" ]]; then
        log "Forcing OS type: ${OS_TYPE}"
      else
        die "Unknown OS type detected: ${detected_id}. Use --os-type to specify."
      fi
      ;;
  esac
}

trim() {
  local value="$1"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"  
  printf '%s' "${value}"  
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -zv|--zephyr-version)
      [[ $# -ge 2 ]] || die "Missing value for $1"
      ZEPHYR_VERSION="$2"
      shift 2
      ;;
    -ir|--install-root)
      [[ $# -ge 2 ]] || die "Missing value for $1"
      INSTALL_ROOT="$2"
      shift 2
      ;;
    -pb|--python-bin)
      [[ $# -ge 2 ]] || die "Missing value for $1"
      PYTHON_BIN_NAME="$2"
      shift 2
      ;;
    --os-type)
      [[ $# -ge 2 ]] || die "Missing value for $1"
      OS_TYPE="$2"
      shift 2
      ;;
    --skip-dnf)
      SKIP_DNF=1
      shift
      ;;
    --skip-apt)
      SKIP_APT=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "Unknown argument: $1"
      ;;
  esac
done

require_command sudo
require_command git
detect_os

if [[ "${OS_TYPE}" == "fedora" ]]; then
  require_command dnf
  if [[ "${SKIP_DNF}" -eq 0 ]]; then
    log "Fedora-specific package installation will proceed"
  fi
elif [[ "${OS_TYPE}" == "ubuntu" ]]; then
  require_command apt-get
  if [[ "${SKIP_APT}" -eq 0 ]]; then
    log "Ubuntu-specific package installation will proceed"
  fi
else
  die "Unsupported OS type: ${OS_TYPE}"  
fi

require_command uv
require_command tar

INSTALL_ROOT="$(realpath -m "${INSTALL_ROOT}")"
VENV_DIR="${INSTALL_ROOT}/.venv"
WORKSPACE_DIR="${INSTALL_ROOT}/zephyrproject"
ZEPHYR_DIR="${WORKSPACE_DIR}/zephyr"
WEST_BIN="${VENV_DIR}/bin/west"
VENV_PYTHON_BIN="${VENV_DIR}/bin/python"
PIP_BIN="${VENV_DIR}/bin/pip"

install_fedora_packages() {
  local group_cmd=(
    sudo dnf -y group install
    development-tools
    c-development
  )
  local pkg_cmd=(
    sudo dnf -y install
    git
    cmake
    ninja-build
    pkgconf-pkg-config
    gperf
    ccache
    dfu-util
    dtc
    wget
    which
    python3-pip
    python3-setuptools
    python3-wheel
    python3-tkinter
    python3.13
    python3.13-devel
    python3.13-tkinter
    xz
    file
    python3-devel
    libusb1-devel
    systemd-devel
    SDL2-devel
  )

  log "Upgrading Fedora packages"
  sudo dnf -y upgrade

  log "Installing Fedora package groups required by Zephyr"
  "${group_cmd[@]}"

  log "Installing Fedora packages required by Zephyr"
  "${pkg_cmd[@]}"
}

install_ubuntu_packages() {
  log "Installing UV using curl (not available in apt)"
  curl -LsSf https://astral.sh/uv/install.sh | sh

  log "Updating Ubuntu packages"
  sudo apt-get update

  log "Installing Ubuntu build-essential (equivalent to Fedora development-tools)"
  sudo apt-get install -y build-essential

  log "Installing Ubuntu libc-dev (equivalent to Fedora c-development)"
  sudo apt-get install -y libc-dev

  log "Installing Ubuntu packages required by Zephyr"
  sudo apt-get install -y \
    git \
    cmake \
    ninja-build \
    pkgconf \
    gperf \
    ccache \
    dfu-util \
    dtc \
    wget \
    which \
    python3-pip \
    python3-setuptools \
    python3-wheel \
    python3-tkinter \
    python3.13 \
    python3.13-dev \
    python3.13-tkinter \
    xz \
    file \
    python3-dev \
    libusb-dev \
    libsystemd-dev \
    libsdl2-dev
}

create_virtualenv() {
  local detected_python

  mkdir -p "${INSTALL_ROOT}"

  require_command "${PYTHON_BIN_NAME}"

  if [[ ! -e "${VENV_DIR}" ]]; then
    log "Creating uv virtual environment at ${VENV_DIR}"
    uv venv --python "${PYTHON_BIN_NAME}" --seed "${VENV_DIR}"
  else
    log "Using existing virtual environment at ${VENV_DIR}"
  fi

  [[ -x "${PIP_BIN}" ]] || die "pip is not available in ${VENV_DIR}. Remove the venv and rerun the installer."

  detected_python="$(${VENV_PYTHON_BIN} -c 'import sys; print(f"python{sys.version_info.major}.{sys.version_info.minor}")')"
  if [[ "${detected_python}" != "${PYTHON_BIN_NAME}"; ]]; then
    die "Existing virtual environment uses ${detected_python}, expected ${PYTHON_BIN_NAME}. Remove ${VENV_DIR} and rerun the installer."
  fi

  log "Using Python interpreter for the local virtual environment: $(${VENV_PYTHON_BIN} --version)"

  log "Upgrading pip in the local virtual environment"
  "${PIP_BIN}" install --upgrade pip

  log "Installing west into the local virtual environment with pip"
  "${PIP_BIN}" install --upgrade west
}

init_or_update_workspace() {
  mkdir -p "${INSTALL_ROOT}"

  if [[ ! -d "${WORKSPACE_DIR}/.west" ]]; then
    log "Initializing west workspace at ${WORKSPACE_DIR}"
    "${WEST_BIN}" init -m https://github.com/zephyrproject-rtos/zephyr --mr "${ZEPHYR_VERSION}" "${WORKSPACE_DIR}"
  fi

  [[ -d "${ZEPHYR_DIR}/.git" ]] || die "Expected Zephyr repository at ${ZEPHYR_DIR}"

  log "Fetching Zephyr refs"
  git -C "${ZEPHYR_DIR}" fetch --tags origin

  log "Checking out Zephyr ref ${ZEPHYR_VERSION}"
  git -C "${ZEPHYR_DIR}" checkout "${ZEPHYR_VERSION}"

  log "Updating west modules"
  (
    cd "${WORKSPACE_DIR}"
    "${WEST_BIN}" update
  )
}

install_python_requirements() {
  "${VENV_PYTHON_BIN}" -m pip --version >/dev/null 2>&1 || die "pip is not available in ${VENV_DIR}. Remove the venv and rerun the installer."

  log "Installing Zephyr Python requirements into the local virtual environment"
  (
    cd "${WORKSPACE_DIR}"
    "${WEST_BIN}" packages pip --install
  )
}

fetch_espressif_blobs() {
  log "Fetching Espressif binary blobs required by Zephyr board support"
  (
    cd "${WORKSPACE_DIR}"
    "${WEST_BIN}" blobs fetch hal_espressif
  )
}

install_zephyr_sdk() {
  local sdk_version

  [[ -f "${ZEPHYR_DIR}/SDK_VERSION" ]] || die "Unable to find ${ZEPHYR_DIR}/SDK_VERSION"
  sdk_version="$(trim "$(cat "${ZEPHYR_DIR}/SDK_VERSION")")"
  [[ -z "${sdk_version}" ]] || die "SDK_VERSION file is empty"

  log "Installing Zephyr SDK ${sdk_version} under ${INSTALL_ROOT}"
  (
    cd "${ZEPHYR_DIR}"
    "${WEST_BIN}" sdk install --version "${sdk_version}" --install-base "${INSTALL_ROOT}"
  )
}

summarize() {
  local sdk_dir_glob
  sdk_dir_glob="${INSTALL_ROOT}/zephyr-sdk-*"

  cat <<EOF

Install completed.

Workspace:
  ${WORKSPACE_DIR}

Zephyr repo:
  ${ZEPHYR_DIR}

west virtual environment:
  ${VENV_DIR}

Zephyr SDK:
  ${sdk_dir_glob}

Examples:
  ${WEST_BIN} --help
  cd ${WORKSPACE_DIR}
  ${WEST_BIN} boards | grep esp32

This installer did not:
  - modify shell startup files
  - export ZEPHYR_SDK_INSTALL_DIR
  - run 'west zephyr-export'
EOF
}

main() {
  case "${OS_TYPE}" in
    fedora)
      if [[ "${SKIP_DNF}" -eq 0 ]]; then
        install_fedora_packages
      else
        log "Skipping Fedora package installation (--skip-dnf)"
      fi
      ;;
    ubuntu)
      if [[ "${SKIP_APT}" -eq 0 ]]; then
        install_ubuntu_packages
      else
        log "Skipping Ubuntu package installation (--skip-apt)"
      fi
      ;;
  esac

  create_virtualenv
  init_or_update_workspace
  install_python_requirements
  fetch_espressif_blobs
  install_zephyr_sdk
  summarize
}

main "$@"

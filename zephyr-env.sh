#!/usr/bin/env bash

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "This script must be sourced, not executed." >&2
  echo "Use: source ${BASH_SOURCE[0]}" >&2
  exit 1
fi

_zephyr_env_trim() {
  local value="$1"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  printf '%s' "${value}"
}

_zephyr_env_prepend_path() {
  local path_entry="$1"

  [[ -d "${path_entry}" ]] || return 0

  case ":${PATH}:" in
    *":${path_entry}:"*) ;;
    *) PATH="${path_entry}:${PATH}" ;;
  esac
}

_zephyr_env_find_sdk_dir() {
  local root="$1"
  local version_file="${root}/zephyrproject/zephyr/SDK_VERSION"
  local sdk_version=""
  local candidate=""

  if [[ -r "${version_file}" ]]; then
    sdk_version="$(_zephyr_env_trim "$(cat "${version_file}")")"
    candidate="${root}/zephyr-sdk-${sdk_version}"
    if [[ -d "${candidate}" ]]; then
      printf '%s' "${candidate}"
      return 0
    fi
  fi

  candidate="$(find "${root}" -maxdepth 1 -mindepth 1 -type d -name 'zephyr-sdk-*' | sort | tail -n 1)"
  if [[ -n "${candidate}" ]]; then
    printf '%s' "${candidate}"
    return 0
  fi

  return 1
}

_zephyr_env_write_vscode_files() {
  local project_dir="$1"
  local vscode_dir="${project_dir}/.vscode"
  local env_script_path="${ZEPHYR_ENV_SCRIPT_PATH}"

  mkdir -p "${vscode_dir}"

  cat > "${vscode_dir}/c_cpp_properties.json" <<EOF
{
  "version": 4,
  "configurations": [
    {
      "name": "Zephyr",
      "compileCommands": "\${workspaceFolder}/build/compile_commands.json",
      "includePath": [
        "\${workspaceFolder}/**",
        "${ZEPHYR_BASE}/**",
        "${ZEPHYR_WORKSPACE_DIR}/modules/**",
        "\${workspaceFolder}/build/zephyr/include/generated/**"
      ],
      "defines": [
        "__ZEPHYR__"
      ],
      "compilerPath": "/usr/bin/gcc",
      "cStandard": "c17",
      "cppStandard": "c++17",
      "intelliSenseMode": "linux-gcc-x64"
    }
  ]
}
EOF

  cat > "${vscode_dir}/tasks.json" <<EOF
{
  "version": "2.0.0",
  "inputs": [
    {
      "id": "zephyrBoard",
      "type": "promptString",
      "description": "Zephyr board name",
      "default": "native_sim"
    },
    {
      "id": "zephyrBuildDir",
      "type": "promptString",
      "description": "Build directory",
      "default": "build"
    },
    {
      "id": "zephyrBuildArgs",
      "type": "promptString",
      "description": "Extra CMake arguments appended after --",
      "default": ""
    }
  ],
  "tasks": [
    {
      "label": "Zephyr: build",
      "type": "shell",
      "command": "bash",
      "args": [
        "-lc",
        "source '${env_script_path}' && west build -b \${input:zephyrBoard} -d \${input:zephyrBuildDir} \${workspaceFolder} -- -DCMAKE_EXPORT_COMPILE_COMMANDS=ON \${input:zephyrBuildArgs}"
      ],
      "group": {
        "kind": "build",
        "isDefault": true
      },
      "problemMatcher": [
        "\$gcc"
      ],
      "options": {
        "cwd": "\${workspaceFolder}"
      }
    },
    {
      "label": "Zephyr: pristine build",
      "type": "shell",
      "command": "bash",
      "args": [
        "-lc",
        "source '${env_script_path}' && west build -p always -b \${input:zephyrBoard} -d \${input:zephyrBuildDir} \${workspaceFolder} -- -DCMAKE_EXPORT_COMPILE_COMMANDS=ON \${input:zephyrBuildArgs}"
      ],
      "problemMatcher": [
        "\$gcc"
      ],
      "options": {
        "cwd": "\${workspaceFolder}"
      }
    },
    {
      "label": "Zephyr: flash",
      "type": "shell",
      "command": "bash",
      "args": [
        "-lc",
        "source '${env_script_path}' && west flash -d \${input:zephyrBuildDir}"
      ],
      "problemMatcher": [],
      "options": {
        "cwd": "\${workspaceFolder}"
      }
    },
    {
      "label": "Zephyr: debug",
      "type": "shell",
      "command": "bash",
      "args": [
        "-lc",
        "source '${env_script_path}' && west debug -d \${input:zephyrBuildDir}"
      ],
      "problemMatcher": [],
      "options": {
        "cwd": "\${workspaceFolder}"
      }
    },
    {
      "label": "Zephyr: debugserver",
      "type": "shell",
      "command": "bash",
      "args": [
        "-lc",
        "source '${env_script_path}' && west debugserver -d \${input:zephyrBuildDir}"
      ],
      "problemMatcher": [],
      "options": {
        "cwd": "\${workspaceFolder}"
      }
    }
  ]
}
EOF

  cat > "${vscode_dir}/launch.json" <<EOF
{
  "version": "0.2.0",
  "inputs": [
    {
      "id": "zephyrElfPath",
      "type": "promptString",
      "description": "Path to the Zephyr ELF file",
      "default": "\${workspaceFolder}/build/zephyr/zephyr.elf"
    },
    {
      "id": "zephyrGdbPath",
      "type": "promptString",
      "description": "Path to the GDB executable",
      "default": "${ZEPHYR_SDK_INSTALL_DIR}/arm-zephyr-eabi/bin/arm-zephyr-eabi-gdb"
    },
    {
      "id": "zephyrGdbServer",
      "type": "promptString",
      "description": "GDB server address",
      "default": "localhost:3333"
    },
    {
      "id": "zephyrOpenOcdConfig",
      "type": "promptString",
      "description": "OpenOCD config arguments",
      "default": "-f interface/stlink.cfg -f target/stm32f4x.cfg"
    }
  ],
  "configurations": [
    {
      "name": "Zephyr: Attach to GDB server (template)",
      "type": "cppdbg",
      "request": "launch",
      "program": "\${input:zephyrElfPath}",
      "cwd": "\${workspaceFolder}",
      "MIMode": "gdb",
      "miDebuggerPath": "\${input:zephyrGdbPath}",
      "miDebuggerServerAddress": "\${input:zephyrGdbServer}",
      "stopAtEntry": false,
      "externalConsole": false,
      "setupCommands": [
        {
          "description": "Enable pretty printing",
          "text": "-enable-pretty-printing",
          "ignoreFailures": true
        }
      ],
      "preLaunchTask": "Zephyr: build"
    },
    {
      "name": "Zephyr: OpenOCD + GDB (template)",
      "type": "cppdbg",
      "request": "launch",
      "program": "\${input:zephyrElfPath}",
      "cwd": "\${workspaceFolder}",
      "MIMode": "gdb",
      "miDebuggerPath": "\${input:zephyrGdbPath}",
      "debugServerPath": "openocd",
      "debugServerArgs": "\${input:zephyrOpenOcdConfig}",
      "serverStarted": "Listening on port 3333 for gdb connections",
      "filterStdout": true,
      "filterStderr": true,
      "stopAtEntry": false,
      "externalConsole": false,
      "setupCommands": [
        {
          "description": "Enable pretty printing",
          "text": "-enable-pretty-printing",
          "ignoreFailures": true
        }
      ],
      "preLaunchTask": "Zephyr: build"
    }
  ]
}
EOF
}

zephyr_vscode_init() {
  local project_dir="${1:-${PWD}}"

  project_dir="$(realpath -m "${project_dir}")"
  _zephyr_env_write_vscode_files "${project_dir}"
  printf 'Wrote VS Code files under %s/.vscode\n' "${project_dir}"
}

ZEPHYR_TOOLS_ROOT="${ZEPHYR_TOOLS_ROOT:-${HOME}/Tools/zephyr}"
ZEPHYR_TOOLS_ROOT="$(realpath -m "${ZEPHYR_TOOLS_ROOT}")"
ZEPHYR_VENV_DIR="${ZEPHYR_TOOLS_ROOT}/.venv"
ZEPHYR_WORKSPACE_DIR="${ZEPHYR_TOOLS_ROOT}/zephyrproject"
ZEPHYR_BASE="${ZEPHYR_WORKSPACE_DIR}/zephyr"
ZEPHYR_ENV_SCRIPT_PATH="$(realpath -m "${BASH_SOURCE[0]}")"

if [[ ! -d "${ZEPHYR_VENV_DIR}" ]]; then
  echo "Zephyr virtual environment not found: ${ZEPHYR_VENV_DIR}" >&2
  return 1
fi

if [[ ! -d "${ZEPHYR_BASE}" ]]; then
  echo "Zephyr repository not found: ${ZEPHYR_BASE}" >&2
  return 1
fi

if ! ZEPHYR_SDK_INSTALL_DIR="$(_zephyr_env_find_sdk_dir "${ZEPHYR_TOOLS_ROOT}")"; then
  echo "Unable to locate a Zephyr SDK under ${ZEPHYR_TOOLS_ROOT}" >&2
  return 1
fi

_zephyr_env_prepend_path "${ZEPHYR_VENV_DIR}/bin"

export PATH
export ZEPHYR_TOOLS_ROOT
export ZEPHYR_VENV_DIR
export ZEPHYR_WORKSPACE_DIR
export ZEPHYR_BASE
export ZEPHYR_SDK_INSTALL_DIR
export ZEPHYR_TOOLCHAIN_VARIANT=zephyr
export ZEPHYR_ENV_SCRIPT_PATH

unset -f _zephyr_env_trim
unset -f _zephyr_env_prepend_path
unset -f _zephyr_env_find_sdk_dir

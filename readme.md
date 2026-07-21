# Targeted Zephyr Installer

`install_zephyr.sh` sets up a Debian-family Zephyr workspace for exactly one MCU family at a time. It installs the Python tools and host dependencies Zephyr needs, then fetches only the selected HAL modules and toolchain instead of downloading the complete Zephyr SDK and module manifest.

## Supported targets

| MCU argument | Zephyr modules | Tools installed | Example board |
| --- | --- | --- | --- |
| `stm32` | `hal_stm32`, `cmsis` | Zephyr SDK `arm-zephyr-eabi` | `nucleo_g071rb` |
| `raspberrypi-pico` | `hal_rpi_pico` | Zephyr SDK `arm-zephyr-eabi` | `rpi_pico` |
| `raspberrypi-4` | None; board support is in Zephyr core | Zephyr SDK `aarch64-zephyr-elf` | `rpi_4b` |
| `raspberrypi-5` | None; board support is in Zephyr core | Zephyr SDK `aarch64-zephyr-elf` | `rpi_5` |
| `xiao-esp32c3` | `hal_espressif` | Espressif RISC-V tools and RF blobs | `xiao_esp32c3` |
| `xiao-esp32c6` | `hal_espressif` | Espressif RISC-V tools and RF blobs | `xiao_esp32c6` |
| `xiao-esp32s3` | `hal_espressif` | Espressif Xtensa tools and RF blobs | `xiao_esp32s3` |
| `xiao-esp32` | `hal_espressif` | Tools for the supported XIAO ESP32 variants and RF blobs | `xiao_esp32c3` |

`pico`, `rp2040`, `rpi-pico`, `rpi-4b`, `rpi-5`, `esp32`, and the common `xaio-esp32*` spelling are accepted aliases. Run `./install_zephyr.sh --list-targets` for the current list.

## Usage

```bash
# STM32 Cortex-M
./install_zephyr.sh --mcu stm32

# Raspberry Pi Pico / RP2040
./install_zephyr.sh --mcu raspberrypi-pico

# Raspberry Pi 4 Model B or Raspberry Pi 5
./install_zephyr.sh --mcu raspberrypi-4
./install_zephyr.sh --mcu raspberrypi-5

# Seeed XIAO ESP32-C6
./install_zephyr.sh --mcu xiao-esp32c6
```

Useful options:

```bash
./install_zephyr.sh --mcu stm32 --zephyr-version v4.3.1
./install_zephyr.sh --mcu stm32 --install-root "$HOME/Tools/zephyr-stm32"
./install_zephyr.sh --mcu xiao-esp32c3 --skip-apt
./install_zephyr.sh --mcu stm32 --python-bin python3.12
```

The installer defaults to `$HOME/Tools/zephyr`, uses a local standard-Python virtual environment, and does not modify shell startup files or run `west zephyr-export`. A separate install root per target family avoids mixing HAL modules and toolchains.

On Debian and Debian-derived systems, the installer runs:

```bash
sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  build-essential git cmake ninja-build gperf ccache device-tree-compiler wget \
  python3 python3-venv python3-pip python3-setuptools python3-wheel python3-dev \
  pkg-config libusb-1.0-0-dev libudev-dev xz-utils file
```

`--skip-dnf` remains accepted as a backward-compatible alias for `--skip-apt`, but it now skips APT installation.

## After installation

Source the provided environment script before using `west`:

```bash
source /path/to/zephyr-env.sh
west build -b nucleo_g071rb samples/hello_world
```

The installer writes `<install-root>/zephyr-target.env`. `zephyr-env.sh` reads it automatically to select the correct toolchain variant: `zephyr` for STM32/Pico or `espressif` for ESP32. ESP32 profiles therefore do not require a Zephyr SDK installation.

For ESP32, `west espressif install` provides the target tools and `west blobs fetch hal_espressif` downloads the required RF blobs. The generic `xiao-esp32` target intentionally installs the tooling needed by C3, C6, and S3 boards; select a specific board argument when only one is needed.

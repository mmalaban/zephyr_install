# Zephyr Installer

`install_zephyr.sh` installs a Zephyr RTOS workspace and its supporting toolchain environment under `$HOME/Tools/zephyr` by default.

The script is designed for Fedora and follows the Zephyr Linux getting-started flow with a few explicit constraints:

- Fedora host dependencies are installed with `sudo dnf`
- a local virtual environment is created with `uv`
- package installation inside that virtual environment is done with standard `pip`, not `uv pip`
- `west` is installed only inside that local virtual environment
- the local virtual environment defaults to `python3.13`
- Zephyr source is installed under `$HOME/Tools/zephyr/zephyrproject`
- Zephyr SDK is installed under `$HOME/Tools/zephyr`
- Espressif blobs are fetched for Zephyr ESP32 board support
- no shell startup files are modified
- no global environment variables are exported
- `west zephyr-export` is not run

## Default layout

After a successful install, the main paths are:

- `$HOME/Tools/zephyr/.venv`
- `$HOME/Tools/zephyr/zephyrproject`
- `$HOME/Tools/zephyr/zephyrproject/zephyr`
- `$HOME/Tools/zephyr/zephyr-sdk-*`

## Requirements

- Fedora host OS
- `sudo`
- `dnf`
- `git`
- `uv`
- `pip` inside the created virtual environment
- `python3.13`
- Fedora Python packaging helpers such as `python3-setuptools` and `python3-wheel` are installed by the script

## Python environment behavior

The installer uses both `uv` and `pip`, but for different purposes:

- `uv` is used only to create the local virtual environment
- `pip` inside that virtual environment is used to upgrade `pip`, install `west`, and satisfy Zephyr Python requirements

This split is intentional. `west packages pip --install` expects `python -m pip` to be available, so package installation is done with standard `pip` rather than `uv pip`.

## Usage

Run the installer with defaults:

```bash
./install_zephyr.sh
```

Install a different Zephyr version or ref:

```bash
./install_zephyr.sh --zephyr-version v4.3.1
```

Short option form:

```bash
./install_zephyr.sh -zv v4.3.1
```

Use a different Python executable for the virtual environment:

```bash
./install_zephyr.sh --python-bin python3.12
```

Install into a different root directory:

```bash
./install_zephyr.sh --install-root "$HOME/Tools/custom-zephyr"
```

Skip the Fedora package installation step:

```bash
./install_zephyr.sh --skip-dnf
```

Show help:

```bash
./install_zephyr.sh --help
```

## Project session setup

`zephyr-env.sh` is a source-able project environment script template. It sets the current shell session up to use the installed Zephyr workspace without modifying global shell startup files.

It exports:

- `ZEPHYR_BASE`
- `ZEPHYR_SDK_INSTALL_DIR`
- `ZEPHYR_TOOLCHAIN_VARIANT=zephyr`
- `PATH` with `$HOME/Tools/zephyr/.venv/bin` prepended

Use it from a project shell:

```bash
source /path/to/zephyr-env.sh
```

By default it expects the Zephyr install at `$HOME/Tools/zephyr`. To override that for a project:

```bash
export ZEPHYR_TOOLS_ROOT="$HOME/Tools/custom-zephyr"
source /path/to/zephyr-env.sh
```

After sourcing it, you can generate VS Code workspace files for the current project:

```bash
source /home/mmalabanan/Projects/install_zephyr/zephyr-env.sh
zephyr_vscode_init
```

Or generate them into a different project directory:

```bash
source /home/mmalabanan/Projects/install_zephyr/zephyr-env.sh
zephyr_vscode_init /path/to/your/zephyr-app
```

This writes:

- `.vscode/c_cpp_properties.json`
- `.vscode/tasks.json`
- `.vscode/launch.json`

The generated tasks automatically source `zephyr-env.sh` before invoking `west`.

## Building in the terminal

Source the environment script, change into the Zephyr application directory, and run `west build`:

```bash
source /home/mmalabanan/Projects/install_zephyr/zephyr-env.sh
cd /path/to/your/zephyr-app
west build -b nucleo_l432kc
```

Pristine rebuild:

```bash
west build -p always -b nucleo_l432kc
```

Use an explicit build directory:

```bash
west build -b nucleo_l432kc -d build/nucleo_l432kc
```

Flash:

```bash
west flash
```

Debug:

```bash
west debug
```

Check the active Zephyr environment:

```bash
echo "$ZEPHYR_BASE"
echo "$ZEPHYR_SDK_INSTALL_DIR"
which west
west --version
```

## Notes

- The script creates the local virtual environment with `uv`, then uses standard `pip` inside that environment to install `west` and the rest of the Python dependencies.
- The script uses `west sdk install` to install the full SDK under the selected install root.
- Project-level wrapper scripts can set `ZEPHYR_SDK_INSTALL_DIR`, `ZEPHYR_BASE`, or other environment variables as needed.
- `zephyr_vscode_init` generates VS Code configuration files with resolved Zephyr paths for the target project directory.
- If an older run created the virtual environment without `pip`, remove `$HOME/Tools/zephyr/.venv` and rerun the installer.
- If Python requirements fail while building `hidapi`, ensure the Fedora packages `pkgconf-pkg-config` and `libusb1-devel` are installed, then rerun the installer with `--skip-dnf` only if those packages are already present.
- If Python requirements fail while compiling `hidapi` with `libudev.h: No such file or directory`, install `systemd-devel`.
- On Fedora 43, the installer now defaults the Zephyr virtual environment to `python3.13` instead of the system-default Python 3.14 to reduce compatibility risk with Python packages in Zephyr's dependency set.
- If `west build -p always` references an old `ZEPHYR_BASE` such as `/opt/zephyrproject/zephyr`, remove the existing project `build/` directory and rebuild so CMake can regenerate against the current Zephyr install.

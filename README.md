![fastpi — boot fast. build anywhere.](assets/fastpi.svg)

Boot Arch Linux from USB into a terminal with [Oh My Pi](https://github.com/can1357/oh-my-pi), pacman, Wi-Fi and Ethernet. The live image includes headless Chromium, Git and GitHub CLI, search and JSON tools, Python, a C/C++ toolchain, and [Paru](https://github.com/Morganamilo/paru) for AUR packages. [Labwc](https://wiki.archlinux.org/title/Labwc) is available on demand; no desktop or Xorg starts at boot.

## Build and boot

1. Fork the repo, enable Actions, and run **Build fastpi**.
2. Leave the inputs blank for an x86-64 BIOS/UEFI ISO. Optionally enter `extra_packages` from `core` or `extra`, enable `persistence`, or enable `arm` for an additional Arch Linux ARM AArch64 UEFI ISO. ARM requires compatible UEFI firmware; this is not a native Raspberry Pi boot image. Secure Boot must be off.
3. Download the artifact for your architecture. Verify the ISO with `sha256sum -c *.iso.sha256`, then write the ISO to a USB drive using an image writer. This erases the selected drive.
4. Ethernet uses DHCP. Run `nmtui` for Wi-Fi and `omp` to start. OMP's appearance and automatic updates are preconfigured; only model/provider setup is needed. Use `/login` or set your provider's API key, or supply a custom `~/.omp/agent/models.yml`. For browser-based login, run `fastpi-login` from the USB console.

Each build uses current signed Arch packages and the latest stable OMP binary. The artifact includes a version and package manifest. The live user can run `sudo pacman -Syu PACKAGE` without a password; the console is not a security boundary.

Use `paru -S <package>` as the live user and review the AUR build files before installing. Use `extra_packages` to add optional tools such as `nodejs npm python-pip ffmpeg imagemagick poppler` or the NVIDIA firmware package `linux-firmware-nvidia`.

Run `labwc -s foot` for the Wayland desktop. Right-click the background for the terminal, Chromium, OMP sign-in, or a return to the console. `fastpi-login` can also open a temporary Wayland sign-in session directly from the console.

The desktop wallpaper is [Pillars of Creation on Wallhaven](https://wallhaven.cc/w/o5dlkm), adapted from the [ESA/Webb image](https://esawebb.org/images/weic2216b/) ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)). Credit: NASA, ESA, CSA, STScI; J. DePasquale, A. Koekemoer, A. Pagan (STScI). Cropped and composited with the fastpi logo.

## Writable USB (optional)

With `persistence` enabled, on Linux run `sudo bash flash-persistent.sh IMAGE.iso /dev/USB_DISK` with the whole, unmounted USB drive. This **erases it** and creates the ext4 overlay in the remaining space. Select **persistent USB** at boot. This is native Archiso persistence, not Ubuntu Casper; the regular RAM-backed entry works without a writable partition.

Use only one fastpi persistence drive at a time. The overlay is unencrypted and can contain Wi-Fi and OMP credentials. Back up files before reflashing; overlays are not migrated between builds.

## Local builds

On native x86-64 Arch Linux, install `archiso`, `grub` and `jq`, then run `sudo bash scripts/build.sh out`. Set `EXTRA_PACKAGES` or `PERSISTENCE=true` in the build environment to match the workflow inputs. On native ARM64 Linux with Docker, use `bash scripts/build-arm-container.sh out`.

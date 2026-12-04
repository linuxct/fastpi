#!/usr/bin/env bash

iso_name=fastpi
iso_label=${FASTPI_ISO_LABEL:?}
iso_version=${FASTPI_BUILD_ID:?}
iso_publisher=fastpi
iso_application='fastpi live USB'
install_dir=fastpi
arch=$(uname -m)
bootmodes=(uefi.grub)
if [[ $arch == x86_64 ]]; then
    bootmodes=(bios.syslinux uefi.grub)
fi
pacman_conf=pacman.conf
airootfs_image_type=squashfs
airootfs_image_tool_options=(-comp xz -b 256K)
file_permissions=(
    [/etc/shadow]='0:0:400'
    [/etc/sudoers.d/fastpi]='0:0:440'
    [/etc/xdg/labwc/autostart]='0:0:755'
    [/home/fastpi]='1000:1000:750'
    [/home/fastpi/.local]='1000:1000:700'
    [/home/fastpi/.local/bin]='1000:1000:700'
    [/home/fastpi/.local/bin/omp]='1000:1000:755'
    [/home/fastpi/.omp]='1000:1000:700'
    [/home/fastpi/.omp/agent]='1000:1000:700'
    [/home/fastpi/.omp/agent/config.yml]='1000:1000:600'
    [/usr/local/bin/fastpi-login]='0:0:755'
    [/usr/local/bin/paru]='0:0:755'
)

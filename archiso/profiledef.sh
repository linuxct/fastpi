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
airootfs_image_type=erofs
airootfs_image_tool_options=(-zlz4hc,12 -E ztailpacking)
file_permissions=(
    [/etc/shadow]='0:0:400'
    [/etc/sudoers.d/fastpi]='0:0:440'
    [/usr/local/bin/omp]='0:0:755'
    [/usr/local/bin/fastpi-login]='0:0:755'
    [/usr/local/lib/fastpi/login-xsession]='0:0:755'
)

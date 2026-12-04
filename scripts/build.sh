#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C.UTF-8

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=scripts/packages.sh
source "$repo/scripts/packages.sh"

fail() { printf 'fastpi: %s\n' "$*" >&2; exit 1; }
[[ $# == 1 ]] || fail 'Usage: bash scripts/build.sh OUTPUT_DIRECTORY'
persistence=${PERSISTENCE:-false}
[[ $persistence == true || $persistence == false ]] || fail 'PERSISTENCE must be true or false'
extra=$(parse_extra_packages "${EXTRA_PACKAGES:-}")
(( EUID == 0 )) || fail 'Run as root inside a native Arch Linux build environment'

arch=$(uname -m)
case $arch in
    x86_64)
        target=linux-x86_64
        kernel=vmlinuz-linux
        mirror='https://geo.mirror.pkgbuild.com/$repo/os/$arch'
        ;;
    aarch64)
        target=linux-arm64
        kernel=vmlinuz-linux-aarch64
        mirror='https://ca.us.mirror.archlinuxarm.org/$arch/$repo'
        ;;
    *) fail "Unsupported build architecture: $arch" ;;
esac

mkdir -p -- "$1"
out=$(realpath -- "$1")
tmp=$(mktemp -d)
trap 'rm -rf --one-file-system -- "$tmp"' EXIT
cp -a -- "$repo/archiso" "$tmp/profile"
profile=$tmp/profile
root=$profile/airootfs
mkdir -p -- "$root/etc/pacman.d" "$root/etc/systemd/system/multi-user.target.wants"
cat > "$profile/pacman.conf" <<EOF
[options]
Architecture = $arch
SigLevel = Required DatabaseOptional

[core]
Server = $mirror

[extra]
Server = $mirror
EOF
cp -- "$profile/pacman.conf" "$root/etc/pacman.conf"

# Use the same signed mirrors for checking extras as for the image build.
if [[ -n $extra ]]; then
    mapfile -t extras <<< "$extra"
    mkdir -- "$tmp/db"
    pacman --config "$profile/pacman.conf" --dbpath "$tmp/db" -Sy --noconfirm
    pacman --config "$profile/pacman.conf" --dbpath "$tmp/db" -Sl core extra > "$tmp/catalog"
    check_extra_packages "${extras[@]}" < "$tmp/catalog"
fi
{
    cat "$profile/packages.common" "$profile/packages.$arch"
    if [[ -n $extra ]]; then printf '%s\n' "$extra"; fi
} | awk 'NF && !/^#/ && !seen[$0]++' > "$tmp/packages"
mv -- "$tmp/packages" "$profile/packages.$arch"

wants=$root/etc/systemd/system/multi-user.target.wants
ln -s /usr/lib/systemd/system/NetworkManager.service "$wants/NetworkManager.service"
ln -s /usr/lib/systemd/system/systemd-timesyncd.service "$wants/systemd-timesyncd.service"
ln -s ../fastpi-keyring.service "$wants/fastpi-keyring.service"
ln -s /dev/null "$root/etc/systemd/system/systemd-firstboot.service"

if [[ $arch == aarch64 ]]; then
    # mkarchiso expects the kernel under /boot/vmlinuz-*, not the ALARM /boot/Image name.
    mkdir -p -- "$root/etc/pacman.d/hooks"
    cat > "$root/etc/pacman.d/hooks/95-fastpi-arm-kernel.hook" <<'EOF'
[Trigger]
Type = Package
Operation = Install
Operation = Upgrade
Target = linux-aarch64

[Action]
Description = Staging the Arch Linux ARM EFI-stub kernel for Archiso
When = PostTransaction
Exec = /usr/bin/ln -f /boot/Image /boot/vmlinuz-linux-aarch64
EOF
fi

export FASTPI_BUILD_ID="$(date -u +%Y%m%d)-$(cut -c1-8 /proc/sys/kernel/random/uuid)"
export FASTPI_ISO_LABEL=FASTPI
if [[ $persistence == true ]]; then
    export FASTPI_ISO_LABEL=FASTPI_PERSIST
    cow="cow_label=FASTPI_COW cow_directory=fastpi/$FASTPI_BUILD_ID-$arch"
    cat >> "$profile/grub/grub.cfg" <<EOF

menuentry 'fastpi (%ARCH%, persistent USB)' --id fastpi-persistent {
    linux /%INSTALL_DIR%/boot/%ARCH%/@KERNEL@ archisobasedir=%INSTALL_DIR% archisosearchuuid=%ARCHISO_UUID% copytoram=n $cow
    initrd /%INSTALL_DIR%/boot/%ARCH%/initramfs-linux.img
}
EOF
    cat >> "$profile/syslinux/syslinux.cfg" <<EOF

LABEL persistent
MENU LABEL fastpi (persistent USB)
LINUX /%INSTALL_DIR%/boot/%ARCH%/vmlinuz-linux
INITRD /%INSTALL_DIR%/boot/%ARCH%/initramfs-linux.img
APPEND archisobasedir=%INSTALL_DIR% archisosearchuuid=%ARCHISO_UUID% copytoram=n $cow
EOF
fi
for cfg in "$profile/grub/"*.cfg; do
    while IFS= read -r line; do printf '%s\n' "${line//@KERNEL@/$kernel}"; done < "$cfg" > "$cfg.new"
    mv -- "$cfg.new" "$cfg"
done

fetch=(curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 15 --speed-limit 1024 --speed-time 45)
"${fetch[@]}" "https://build.stencil.so/api/products/omp/latest/$target?channel=stable" > "$tmp/omp.json"
version=$(jq -er '.build.version | select(test("^[0-9]+\\.[0-9]+\\.[0-9]+$"))' "$tmp/omp.json")
sha=$(jq -er '.file.sha256 | select(test("^[0-9a-f]{64}$"))' "$tmp/omp.json")
url=$(jq -er '.download | select(startswith("https://"))' "$tmp/omp.json")
omp=$root/home/fastpi/.local/bin/omp
mkdir -p -- "$(dirname -- "$omp")"
"${fetch[@]}" --output "$omp" "$url"
printf '%s  %s\n' "$sha" "$omp" | sha256sum --check --status || fail 'OMP binary checksum mismatch'
license=$root/usr/local/share/licenses/omp
mkdir -p -- "$license"
"${fetch[@]}" --output "$license/LICENSE" "https://raw.githubusercontent.com/can1357/oh-my-pi/v$version/LICENSE"
bash "$repo/scripts/stage-paru.sh" "$arch" "$root" > "$tmp/paru.manifest"

mkarchiso -v -w "$tmp/work" -o "$tmp" "$profile"
arch-chroot -u 1000:1000 "$tmp/work/$arch/airootfs" \
    /usr/bin/env HOME=/home/fastpi USER=fastpi /bin/bash -lc \
    'test -w "$HOME/.local/bin" && test -w "$HOME/.omp/agent/config.yml" && omp --version && paru --version'
image=fastpi-$FASTPI_BUILD_ID-$arch.iso
pkglist=$tmp/work/iso/fastpi/pkglist.$arch.txt
archiso_version=${FASTPI_ARCHISO_VERSION:-$(pacman -Q archiso | cut -d ' ' -f2)}
{
    printf 'architecture=%s\nfastpi_revision=%s\narchiso_version=%s\nomp_version=%s\nomp_sha256=%s\npersistence=%s\n' \
        "$arch" "${FASTPI_REVISION:-unknown}" "$archiso_version" "$version" "$sha" "$persistence"
    cat -- "$tmp/paru.manifest"
    printf '\n[packages]\n'
    cat -- "$pkglist"
} > "$tmp/$image.manifest.txt"
(cd "$tmp" && sha256sum -- "$image" > "$image.sha256")
if [[ $persistence == true ]]; then
    install -m 755 -- "$repo/scripts/flash-persistent.sh" "$out/flash-persistent.sh"
fi
mv -- "$tmp/$image" "$tmp/$image.sha256" "$tmp/$image.manifest.txt" "$out/"

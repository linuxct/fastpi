#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 1 || -z ${1-} ]]; then
    printf 'Usage: bash scripts/build-arm-container.sh OUT\n' >&2
    exit 2
fi
if [[ $(uname -sm) != 'Linux aarch64' ]]; then
    printf 'The ARM ISO builder requires a native AArch64 Linux runner.\n' >&2
    exit 1
fi

# These tools are preinstalled on the ubuntu-24.04-arm GitHub runner.
for tool in curl docker gpg gpgv sha256sum; do
    if ! command -v "$tool" >/dev/null; then
        printf 'Missing runner dependency: %s\n' "$tool" >&2
        exit 1
    fi
done
docker info >/dev/null

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
mkdir -p -- "$1"
out_dir=$(cd -- "$1" && pwd -P)
scratch=$(mktemp -d)
scratch=$(cd -- "$scratch" && pwd -P)
image=
cleanup() {
    if [[ -n $image ]]; then
        docker image rm "$image" >/dev/null || true
    fi
    rm -rf -- "$scratch"
}
trap cleanup EXIT

readonly platform=linux/arm64
readonly mirror=https://ca.us.mirror.archlinuxarm.org
readonly rootfs_url=$mirror/os/ArchLinuxARM-aarch64-latest.tar.gz
# Arch Linux ARM's published release and package signing key.
readonly alarm_signer=68B3537F39A313B3E574D06777193F152BDBE6A6
# Archiso is not published by ALARM. Pin the v92 release's standalone mkarchiso.
readonly archiso_version=92
readonly archiso_commit=8e3ead17e1e5cfde503534d23be918b8787d3dd3
readonly archiso_sha256=f91ac48ebca42a7417b7710d84d5e35c235b333f7e0d34b2d4c9397b189f492b
fetch() {
    curl --fail --silent --show-error --location --proto '=https' --retry 3 --output "$2" "$1"
}

fetch "https://raw.githubusercontent.com/archlinux/archiso/$archiso_commit/archiso/mkarchiso" "$scratch/mkarchiso"
(cd -- "$scratch" && printf '%s  mkarchiso\n' "$archiso_sha256" | sha256sum --check)

mkdir -m 700 -- "$scratch/gnupg"
fetch "https://keyserver.ubuntu.com/pks/lookup?op=get&search=0x$alarm_signer" "$scratch/release.asc"
gpg --no-options --batch --homedir "$scratch/gnupg" --import "$scratch/release.asc"
# Export only the pinned fingerprint; arbitrary keys in the response are not trusted.
gpg --no-options --batch --homedir "$scratch/gnupg" --export "$alarm_signer" >"$scratch/release.gpg"
fetch "$rootfs_url.sig" "$scratch/rootfs.tar.gz.sig"
printf 'Downloading signed Arch Linux ARM root filesystem...\n'
fetch "$rootfs_url" "$scratch/rootfs.tar.gz"
gpgv --homedir "$scratch/gnupg" --keyring "$scratch/release.gpg" \
    "$scratch/rootfs.tar.gz.sig" "$scratch/rootfs.tar.gz"
image=$(docker import --platform "$platform" "$scratch/rootfs.tar.gz")
rm -- "$scratch/rootfs.tar.gz"

# Docker parses --mount as CSV. Quote the complete source field for commas in paths.
docker run --rm --privileged --platform "$platform" --interactive --workdir /src \
    --mount "type=bind,\"source=${repo_dir//\"/\"\"}\",target=/src,readonly" \
    --mount "type=bind,\"source=${out_dir//\"/\"\"}\",target=/out" \
    --mount "type=bind,\"source=${scratch//\"/\"\"}/mkarchiso\",target=/bootstrap-mkarchiso,readonly" \
    --env EXTRA_PACKAGES --env PERSISTENCE --env FASTPI_REVISION \
    --env "FASTPI_ARCHISO_VERSION=$archiso_version" \
    "$image" /bin/bash -s -- "$mirror" <<'CONTAINER'
set -euo pipefail

printf 'Server = %s/$arch/$repo\n' "$1" >/etc/pacman.d/mirrorlist
# ALARM signs packages, not repository databases. Preserve Docker's network mounts.
cat >/etc/pacman.conf <<'PACMAN'
[options]
Architecture = aarch64
CheckSpace
ParallelDownloads = 5
DownloadUser = alpm
SigLevel = Required DatabaseOptional
NoExtract = etc/hostname etc/hosts etc/resolv.conf

[core]
Include = /etc/pacman.d/mirrorlist

[extra]
Include = /etc/pacman.d/mirrorlist

[alarm]
Include = /etc/pacman.d/mirrorlist
PACMAN

pacman-key --init
pacman-key --populate archlinuxarm
pacman -Syu --noconfirm --needed archlinuxarm-keyring arch-install-scripts curl dosfstools \
    e2fsprogs erofs-utils git grub jq libarchive libisoburn mkinitcpio-archiso mtools rsync squashfs-tools

# ALARM's arm64-efi GRUB uses firmware input instead of the x86 keyboard and
# USB modules that upstream v92 requests unconditionally.
install -m 0755 /bootstrap-mkarchiso /usr/local/bin/mkarchiso
sed -i -E '/grubmodules=\(all_video /,/zstd\)$/ s/\b(at_keyboard|keylayouts|usb|usbserial_[[:alnum:]_]+) //g' \
    /usr/local/bin/mkarchiso

# The mounted checkout is owned by the runner, not the container's root user.
git config --global --add safe.directory /src
exec bash scripts/build.sh /out
CONTAINER

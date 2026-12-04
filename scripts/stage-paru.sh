#!/usr/bin/env bash
set -euo pipefail

[[ $# == 2 ]] || { printf 'Usage: %s ARCH IMAGE_ROOT\n' "$0" >&2; exit 2; }
arch=$1
root=$2
version=2.2.1
commit=f3448894939f665befeed319a569eea13f6e21f0
case $arch in
    x86_64) sha=dca66fdd2b7c8e0ceff1133dbf5ba552cfa486af88f807170dd9b6ca0909d745 ;;
    aarch64) sha=7b3c18574988c64796ee043030f60ea0ce449b967287155d366f5676439f35e3 ;;
    *) printf 'Unsupported Paru architecture: %s\n' "$arch" >&2; exit 1 ;;
esac

archive=$(mktemp)
trap 'rm -f -- "$archive"' EXIT
fetch=(curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 15 --speed-limit 1024 --speed-time 45)
"${fetch[@]}" --output "$archive" \
    "https://github.com/Morganamilo/paru/releases/download/v$version/paru-v$version-$arch.tar.zst"
printf '%s  %s\n' "$sha" "$archive" | sha256sum --check --status || {
    printf 'Paru archive checksum mismatch (%s v%s)\n' "$arch" "$version" >&2
    exit 1
}

license=$root/usr/local/share/licenses/paru
install -d -- "$root/usr/local/bin" "$license"
bsdtar -xOf "$archive" paru | install -m 755 /dev/stdin "$root/usr/local/bin/paru"
"${fetch[@]}" --output "$license/LICENSE" "https://raw.githubusercontent.com/Morganamilo/paru/$commit/LICENSE"
printf 'paru_version=%s\nparu_sha256=%s\nparu_source=https://github.com/Morganamilo/paru/archive/%s.tar.gz\n' \
    "$version" "$sha" "$commit"

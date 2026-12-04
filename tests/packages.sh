#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
# shellcheck source=scripts/packages.sh
source scripts/packages.sh

[[ $(parse_extra_packages "") == "" ]]
[[ $(parse_extra_packages $' jq,ffmpeg \t jq\npython-pip, 7zip\r\n') == $'jq\nffmpeg\npython-pip\n7zip' ]]
for invalid in --noconfirm ../file 'core/jq' 'pkg=1' 'pkg;id' 'https://example.com/pkg' '$(id)'; do
    if parse_extra_packages "$invalid" >/dev/null 2>&1; then
        printf 'Accepted invalid input: %s\n' "$invalid" >&2
        exit 1
    fi
done
catalog=$'core pacman 7.1 \nextra jq 1.8 \nextra python-pip 25.3 \nmultilib lib32-glibc 2.42 '
check_extra_packages pacman jq python-pip <<< "$catalog"
for invalid in lib32-glibc does-not-exist; do
    if check_extra_packages "$invalid" <<< "$catalog" 2>/dev/null; then
        printf 'Accepted package absent from configured repos: %s\n' "$invalid" >&2
        exit 1
    fi
done
printf '%s\n' 'Package input tests passed.'

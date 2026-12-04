export PI_BROWSER_WEBKIT=0
if [[ ${USER:-} == fastpi ]]; then
    export PATH="$HOME/.local/bin:$PATH"
fi
if [[ $- == *i* && -t 1 && ${USER:-} == fastpi && -z ${DISPLAY:-}${WAYLAND_DISPLAY:-} ]]; then
    printf '\n'
    if [[ ${TERM:-dumb} != dumb && -z ${NO_COLOR:-} ]]; then
        printf '\033[1;95m'
    fi
    printf '%s\n' \
        '    ____           __        _' \
        '   / __/___ ______/ /_____  (_)' \
        '  / /_/ __ `/ ___/ __/ __ \/ /' \
        ' / __/ /_/ (__  ) /_/ /_/ / /' \
        '/_/  \__,_/____/\__/ .___/_/' \
        '                  /_/'
    if [[ ${TERM:-dumb} != dumb && -z ${NO_COLOR:-} ]]; then
        printf '\033[0m'
    fi
    printf '\n%s\n%s\n\n' '  >> BOOT FAST. BUILD ANYWHERE.' '     Arch Linux live USB / Oh My Pi'
    printf '     %-15s %s\n' \
        omp 'start Oh My Pi' \
        nmtui 'connect to Wi-Fi' \
        fastpi-login 'browser sign-in' \
        labwc 'start the Wayland desktop'
    printf '\n'
fi

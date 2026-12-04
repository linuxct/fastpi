export PI_BROWSER_WEBKIT=0
if [[ $- == *i* && ${USER:-} == fastpi && -z ${DISPLAY:-} ]]; then
    printf '%s\n' 'omp: start Oh My Pi   nmtui: connect Wi-Fi   fastpi-login: browser sign-in'
fi

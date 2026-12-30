# path_helper (/etc/zprofile) moves macOS's system dirs to the front of PATH,
# so BSD tools shadow nix's GNU ones and /usr/bin outranks our own bin dirs.
# Move the system dirs back to the end, keeping everything else in order.
typeset -U path PATH
() {
    local -a sys=(${(f)"$(/bin/cat /etc/paths /etc/paths.d/*(N) 2>/dev/null)"})
    path=(${path:|sys} ${path:*sys})
}

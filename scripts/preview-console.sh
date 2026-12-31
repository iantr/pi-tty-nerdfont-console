#!/usr/bin/env bash
# Preview the Nerd Font with the packaged kmscon unit on a spare console.
set -euo pipefail

usage() {
    cat <<'USAGE'
Usage: sudo bash scripts/preview-console.sh start [font-size]
       sudo bash scripts/preview-console.sh status|stop

Uses tty4 and runtime-only configuration. Switch to it with Ctrl+Alt+F4;
return to the previous console before stopping it. Default font size: 14.
USAGE
}

die() { printf 'preview-console: %s\n' "$*" >&2; exit 1; }
case "${1:-}" in
    -h|--help) usage; exit 0 ;;
    start) [[ $# -le 2 && ${2:-14} =~ ^[1-9][0-9]?$ ]] || die 'font size must be 1–99' ;;
    status|stop) [[ $# -eq 1 ]] || die 'unexpected argument' ;;
    *) usage >&2; exit 2 ;;
esac
[[ $EUID -eq 0 ]] || die 'run with sudo'

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
vt=tty4
unit=kmsconvt@${vt}.service
getty=getty@${vt}.service
runtime=/run/nerdfont-console-preview
confdir=/run/systemd/system/${unit}.d
conf=$confdir/nerdfont-console-preview.conf
active_vt=/sys/class/tty/tty0/active

[[ -r $active_vt && -c /dev/$vt ]] || die 'Linux virtual consoles are unavailable'
exec 9>/run/lock/nerdfont-console-preview.lock
flock -n 9 || die 'another preview operation is in progress'

case $1 in
    start)
        [[ $(<"$active_vt") != "$vt" ]] || die 'switch away from tty4 first'
        [[ $(systemctl show "$unit" -p LoadState --value) == loaded ]] || die 'install the packaged kmscon unit first'
        [[ $(systemctl show "$unit" -p UnitFileState --value) == disabled ]] || die 'tty4 is already configured at boot'
        for service in "$unit" "$getty"; do
            [[ $(systemctl show "$service" -p ActiveState --value) == inactive ]] || die "tty4 is occupied by $service"
        done
        [[ -x /usr/bin/kmscon ]] || die 'kmscon is unavailable'
        family='CaskaydiaCove Nerd Font Mono'
        command -v fc-match >/dev/null || die 'install fontconfig first'
        match=$(fc-match -f '%{family}\n' "$family")
        [[ ${match%%,*} == "$family" ]] || die "install $family first (see the README)"
        [[ ! -e $confdir && ! -L $confdir ]] || die 'tty4 already has a runtime drop-in directory'
        if [[ -d /etc/systemd/system/${unit}.d ]]; then
            die 'tty4 already has a persistent drop-in directory'
        fi
        mkdir -m 755 "$runtime" || die 'preview files already exist; check status or stop first'
        if ! mkdir -m 755 "$confdir"; then
            rmdir "$runtime"
            die 'could not create the runtime drop-in directory'
        fi
        cleanup_failed_start() {
            [[ -f $conf ]] && rm -- "$conf"
            [[ -f $runtime/kmscon.conf ]] && rm -- "$runtime/kmscon.conf"
            rmdir "$confdir" "$runtime"
            systemctl daemon-reload
        }
        trap cleanup_failed_start EXIT
        sed "s/^font-size=.*/font-size=${2:-14}/" "$repo/configs/kmscon.conf" > "$runtime/kmscon.conf"
        cat > "$conf" <<DROPIN
[Unit]
OnFailure=

[Service]
ExecStart=
ExecStart=/usr/bin/kmscon --vt=$vt --no-switchvt --configdir=$runtime --verbose
DROPIN
        systemctl daemon-reload
        systemctl start "$unit"
        if ! systemctl is-active --quiet "$unit"; then
            systemctl stop "$unit"
            die 'kmscon did not stay active; inspect its journal'
        fi
        trap - EXIT
        printf 'Preview running on tty4. Press Ctrl+Alt+F4 at the Pi.\n'
        ;;
    status)
        [[ -f $conf && -f $runtime/kmscon.conf ]] || die 'no preview configured'
        systemctl is-active "$unit"
        if [[ $(<"$active_vt") != "$vt" ]]; then
            printf 'tty4 is in the background. Switch to it to verify the HDMI device.\n'
            exit 0
        fi
        pid=$(systemctl show "$unit" -p MainPID --value)
        [[ $pid =~ ^[1-9][0-9]*$ ]] || die 'no running kmscon process'
        for fd in /proc/"$pid"/fd/*; do
            device=$(readlink "$fd") || continue
            [[ $device =~ ^/dev/dri/card[0-9]+$ ]] || continue
            card=${device##*/}
            for connector in /sys/class/drm/"$card"-HDMI-*/status; do
                [[ -r $connector && $(<"$connector") == connected ]] || continue
                printf 'Foreground tty4: kmscon holds %s (%s connected).\n' "$device" "$(basename "$(dirname "$connector")")"
                exit 0
            done
        done
        die 'kmscon has no DRM file descriptor for a connected HDMI output'
        ;;
    stop)
        [[ -f $conf && -f $runtime/kmscon.conf ]] || die 'no preview configured'
        [[ $(<"$active_vt") != "$vt" ]] || die 'switch away from tty4 before stopping the preview'
        systemctl stop "$unit"
        rm -- "$conf" "$runtime/kmscon.conf"
        rmdir "$confdir" "$runtime"
        systemctl daemon-reload
        printf 'Preview stopped. Normal console and boot settings are unchanged.\n'
        ;;
esac

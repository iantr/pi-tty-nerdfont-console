#!/usr/bin/env bash
# Configure the Pi 5's next boot to start a normal kmscon login on tty1.
set -euo pipefail

usage() {
    cat <<'USAGE'
Usage: sudo bash install.sh --pi5 [--font-size 14] [--dry-run]
       sudo bash install.sh --pi5 --rollback [--dry-run]

For Raspberry Pi 5 Model B on Debian trixie arm64. Requires packaged kmscon
10.0.4+ and CaskaydiaCove Nerd Font Mono. Changes tty1 at the next boot.
USAGE
}

die() { printf 'pi5-console: %s\n' "$*" >&2; exit 1; }
bad_arg() { printf 'pi5-console: %s\n' "$*" >&2; exit 2; }
size=14
size_given=0
rollback=0
dry_run=0
while (( $# )); do
    case $1 in
        --font-size)
            [[ ${2:-} =~ ^[1-9][0-9]?$ ]] || bad_arg 'font size must be 1–99'
            size=$2; size_given=1; shift ;;
        --rollback) rollback=1 ;;
        --dry-run) dry_run=1 ;;
        --help|-h) usage; exit 0 ;;
        *) bad_arg "unknown option: $1" ;;
    esac
    shift
done
(( !rollback || !size_given )) || bad_arg '--rollback does not accept a font size'
(( EUID == 0 )) || die 'run with sudo'
[[ -r /proc/device-tree/model ]] || die 'cannot read the board model'
[[ $(tr -d '\0' < /proc/device-tree/model) == 'Raspberry Pi 5 Model B'* ]] || die 'this option requires a Raspberry Pi 5 Model B'
# shellcheck disable=SC1091
. /etc/os-release
[[ ${VERSION_CODENAME:-} == trixie && $(dpkg --print-architecture) == arm64 ]] || die 'this option requires trixie arm64'

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
wantdir=/etc/systemd/system/getty.target.wants
stock=$wantdir/getty@tty1.service
new=$wantdir/kmsconvt@tty1.service
stock_unit=/usr/lib/systemd/system/getty@.service
kms_unit=/usr/lib/systemd/system/kmsconvt@.service
config=/etc/kmscon/pi5-console
confdir=/etc/systemd/system/kmsconvt@tty1.service.d
dropin=$confdir/pi5-console.conf

path_absent() { [[ ! -e $1 && ! -L $1 ]]; }
link_to() { [[ -L $1 && $(readlink -f -- "$1") == "$2" ]]; }
render_dropin() {
    cat <<'DROPIN'
# Managed by pi-tty-nerdfont-console: install.sh --pi5
[Service]
ExecStart=
ExecStart=/usr/bin/kmscon --vt=tty1 --no-switchvt --configdir=/etc/kmscon/pi5-console
DROPIN
}
our_files() {
    [[ -d $config && ! -L $config && -d $confdir && ! -L $confdir && -f $dropin && ! -L $dropin && -f $config/kmscon.conf && ! -L $config/kmscon.conf ]] &&
        render_dropin | cmp -s - "$dropin"
}

[[ -f $stock_unit && -d $wantdir && ! -L $wantdir ]] || die 'expected Debian getty layout is unavailable'
if ((!dry_run)); then
    exec 9>/run/lock/pi5-nerdfont-console.lock
    flock -n 9 || die 'another Pi 5 console operation is in progress'
fi

if ((rollback)); then
    if ! { link_to "$new" "$kms_unit" && path_absent "$stock" && our_files; }; then
        die 'no managed Pi 5 installation to roll back'
    fi
    # Refuse to touch an administrator's extra drop-ins or files.
    shopt -s nullglob dotglob
    config_files=("$config"/*); instance_files=("$confdir"/*)
    [[ ${#config_files[@]} -eq 1 && ${#instance_files[@]} -eq 1 ]] || die 'additional config files present; review manually'
    printf 'Restore the stock tty1 boot login and remove the Pi 5 config.\n'
    (( !dry_run )) || exit 0
    ln -s -- "$stock_unit" "$stock"
    rm -- "$new" "$dropin" "$config/kmscon.conf"
    rmdir -- "$config" "$confdir"
    systemctl daemon-reload
    if ! { link_to "$stock" "$stock_unit" && path_absent "$new"; }; then
        die 'stock boot links failed verification'
    fi
    printf 'Stock console restored for the next boot.\n'
    exit 0
fi

installed=$(dpkg-query -W -f='${db:Status-Status} ${Version}' kmscon 2>/dev/null) || die 'install the packaged kmscon first (see the README)'
if [[ $installed != 'installed '* ]] || ! dpkg --compare-versions "${installed#installed }" ge 10.0.4; then
    die 'install packaged kmscon 10.0.4 or newer (see the README)'
fi
[[ -x /usr/bin/kmscon && -f $kms_unit && -d /etc/kmscon ]] || die 'packaged kmscon files are missing'
[[ $(systemctl show kmsconvt@tty1.service -p FragmentPath --value) == "$kms_unit" ]] || die 'tty1 kmscon unit is overridden'
[[ $(systemctl show kmsconvt@tty1.service -p OnFailure --value) == getty@tty1.service ]] || die 'tty1 fallback differs from the packaged unit'
[[ $(systemctl show getty@tty1.service -p FragmentPath --value) == "$stock_unit" ]] || die 'stock tty1 unit is overridden'
command -v fc-match >/dev/null || die 'install fontconfig first'
family='CaskaydiaCove Nerd Font Mono'
match=$(fc-match -f '%{family}\n' "$family")
[[ ${match%%,*} == "$family" ]] || die "install $family first (see the README)"
render_config() { sed "s/^font-size=.*/font-size=$size/" "$repo/configs/kmscon.conf"; }
if link_to "$new" "$kms_unit" && path_absent "$stock" && our_files; then
    render_config | cmp -s - "$config/kmscon.conf" || die 'existing Pi 5 config differs; roll back before changing the font size'
    printf 'Pi 5 console is already configured for boot.\n'
    exit 0
fi
link_to "$stock" "$stock_unit" || die 'stock tty1 boot link is missing or customized'
for path in "$new" "$config" "$confdir"; do
    path_absent "$path" || die "existing path: $path"
done
[[ -z $(systemctl show kmsconvt@tty1.service -p DropInPaths --value) ]] || die 'tty1 kmscon already has a drop-in'
[[ -z $(systemctl show getty@tty1.service -p DropInPaths --value) ]] || die 'stock tty1 getty already has a drop-in'
printf 'Set tty1 boot login to kmscon with %s, size %s.\n' "$family" "$size"
(( !dry_run )) || exit 0

# Switch only the two instance boot links. Keep the generic autovt alias.
# Neither reloading systemd nor changing these links stops the current login.
made_config=0
made_confdir=0
made_link=0
undo_failed_install() {
    if path_absent "$stock"; then ln -s -- "$stock_unit" "$stock" || return; fi
    if ((made_link)); then rm -- "$new"; fi
    if ((made_confdir)); then rm -f -- "$dropin"; rmdir -- "$confdir"; fi
    if ((made_config)); then rm -f -- "$config/kmscon.conf"; rmdir -- "$config"; fi
    systemctl daemon-reload
}
trap undo_failed_install EXIT
mkdir -m 755 -- "$config"; made_config=1
mkdir -m 755 -- "$confdir"; made_confdir=1
render_config > "$config/kmscon.conf"
render_dropin > "$dropin"
ln -s -- "$kms_unit" "$new"; made_link=1
rm -- "$stock"
systemctl daemon-reload
if ! { link_to "$new" "$kms_unit" && path_absent "$stock" && our_files; }; then
    die 'boot config failed verification'
fi
wants=$(systemctl show getty.target -p Wants --value)
[[ " $wants " == *' kmsconvt@tty1.service '* && " $wants " != *' getty@tty1.service '* ]] || die 'systemd did not select the new tty1 boot service'
trap - EXIT
printf 'Pi 5 console enabled for the next boot. The current session is unchanged.\n'

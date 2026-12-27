#!/bin/bash
# Install personal configuration files on Debian / Ubuntu.
set -euo pipefail

die() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

usage() {
    cat <<'EOF'
Usage: bash deploy.sh [--no-packages] [--help]

Install dependencies with APT and copy configuration files to the current
user's HOME. Back up changed files before replacing them.
Rerunning the script does not create redundant backups.

  --no-packages  Copy configuration files only (dependencies already installed).
  --help        Show this help.

Run without sudo: only APT uses sudo, or su when sudo is unavailable.
When run directly as root, the script configures the root account.
EOF
}

install_packages=true
for argument in "$@"; do
    case "$argument" in
        --no-packages) install_packages=false ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option: $argument (see --help)" ;;
    esac
done

if (( EUID == 0 )) && [[ -n ${SUDO_USER:-} && ${SUDO_USER} != root ]]; then
    die 'run without sudo to configure your account; the script elevates privileges only for APT.'
fi

[[ -n ${HOME:-} && $HOME == /* && -d $HOME && -w $HOME ]] || die 'HOME must be an absolute, writable directory.'
[[ -r /etc/os-release ]] || die 'cannot determine the distribution.'
# shellcheck source=/etc/os-release
. /etc/os-release
case "${ID:-}" in
    debian|ubuntu) ;;
    *) die 'only Debian and Ubuntu are supported.' ;;
esac

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
config_home=${XDG_CONFIG_HOME:-$HOME/.config}
[[ $config_home == /* ]] || die 'XDG_CONFIG_HOME must be an absolute path.'

sources=(bashrc vimrc tmux.conf gdbinit minirc.dfl rc_ssh mc/ini mc/panels.ini)
destinations=(
    "$HOME/.bashrc" "$HOME/.vimrc" "$HOME/.tmux.conf" "$HOME/.gdbinit"
    "$HOME/.minirc.dfl" "$HOME/.ssh/rc" "$config_home/mc/ini" "$config_home/mc/panels.ini"
)

# Check sources and destinations before installing anything.
for index in "${!sources[@]}"; do
    [[ -f $script_dir/${sources[index]} ]] || die "missing file: ${sources[index]}"
    [[ ! -d ${destinations[index]} ]] || die "a directory occupies ${destinations[index]}"
done

packages=(
    git ca-certificates bash-completion vim vim-pathogen vim-airline vim-syntastic
    pyflakes3 pycodestyle tmux mc gdb minicom jq less ncurses-bin ncurses-term openssh-client sshfs openssl
)

if "$install_packages"; then
    command -v apt-get >/dev/null || die 'apt-get was not found.'
    printf 'Installing dependencies on %s…\n' "${PRETTY_NAME:-$ID}"
    if (( EUID == 0 )); then
        apt-get update
        apt-get install -y --no-install-recommends "${packages[@]}"
    elif command -v sudo >/dev/null; then
        sudo apt-get update
        sudo apt-get install -y --no-install-recommends "${packages[@]}"
    elif command -v su >/dev/null; then
        printf 'sudo is unavailable: enter the root password for APT.\n'
        printf -v apt_command 'apt-get update && apt-get install -y --no-install-recommends'
        for package in "${packages[@]}"; do
            printf -v apt_command '%s %q' "$apt_command" "$package"
        done
        su -c "$apt_command"
    else
        die 'run as root or install sudo/su to use APT.'
    fi
fi

bash "$script_dir/install-ssh-pubkey.sh"

backup_dir=
staged_file=
trap 'if [[ -n $staged_file ]]; then rm -f -- "$staged_file"; fi' EXIT

for index in "${!sources[@]}"; do
    source_file=$script_dir/${sources[index]}
    destination=${destinations[index]}
    mode=644
    [[ ${sources[index]} != rc_ssh ]] || mode=700

    if [[ -f $destination && ! -L $destination ]] && cmp -s -- "$source_file" "$destination"; then
        # An unchanged file does not need another backup.
        chmod "$mode" -- "$destination"
        printf 'Already installed: %s\n' "$destination"
        continue
    fi

    if [[ -e $destination || -L $destination ]]; then
        if [[ -z $backup_dir ]]; then
            mkdir -p -- "$HOME/.config-backups/chall-tools"
            backup_dir=$(mktemp -d "$HOME/.config-backups/chall-tools/$(date -u +%Y%m%dT%H%M%SZ).XXXXXX")
        fi
        # Source names also preserve the MC directory layout.
        backup_file=$backup_dir/${sources[index]}
        mkdir -p -- "$(dirname -- "$backup_file")"
        cp -a -- "$destination" "$backup_file"
        printf 'Backup: %s -> %s\n' "$destination" "$backup_file"
    fi

    mkdir -p -- "$(dirname -- "$destination")"
    staged_file=$(mktemp "$(dirname -- "$destination")/.chall-tools.XXXXXX")
    install -m "$mode" -- "$source_file" "$staged_file"
    mv -fT -- "$staged_file" "$destination"
    staged_file=
    printf 'Installed: %s\n' "$destination"
done

chmod 700 -- "$HOME/.ssh"
printf '\nInstallation complete for %s.\n' "$HOME"
if [[ -n $backup_dir ]]; then
    printf 'Backups: %s\n' "$backup_dir"
fi
printf 'Open a new terminal or run: source ~/.bashrc\n'
printf 'Minicom uses /dev/ttyUSB0; the account needs port access (dialout group).\n'

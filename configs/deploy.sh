#!/bin/bash
# Installation des configurations personnelles sur Debian / Ubuntu.
set -euo pipefail

die() {
    printf 'Erreur : %s\n' "$*" >&2
    exit 1
}

usage() {
    cat <<'EOF'
Usage : bash deploy.sh [--no-packages] [--help]

Installe les dépendances avec APT et copie les configurations dans le HOME
de l'utilisateur courant. Les fichiers différents sont sauvegardés avant
remplacement. Le script peut être relancé sans multiplier les sauvegardes.

  --no-packages  Copier seulement les configurations (dépendances déjà présentes).
  --help        Afficher cette aide.

Lancer sans sudo : seul APT utilise sudo, ou su si sudo est absent.
Lancé directement par root, le script configure le compte root.
EOF
}

install_packages=true
for argument in "$@"; do
    case "$argument" in
        --no-packages) install_packages=false ;;
        -h|--help) usage; exit 0 ;;
        *) die "option inconnue : $argument (voir --help)" ;;
    esac
done

if (( EUID == 0 )) && [[ -n ${SUDO_USER:-} && ${SUDO_USER} != root ]]; then
    die 'relancer sans sudo pour configurer votre compte ; le script élève seulement les droits pour APT.'
fi

[[ -n ${HOME:-} && $HOME == /* && -d $HOME && -w $HOME ]] || die 'HOME doit être un répertoire absolu accessible en écriture.'
[[ -r /etc/os-release ]] || die 'impossible de déterminer la distribution.'
# shellcheck source=/etc/os-release
. /etc/os-release
case "${ID:-}" in
    debian|ubuntu) ;;
    *) die 'seules Debian et Ubuntu sont prises en charge.' ;;
esac

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
config_home=${XDG_CONFIG_HOME:-$HOME/.config}
[[ $config_home == /* ]] || die 'XDG_CONFIG_HOME doit être un chemin absolu.'

sources=(bashrc vimrc tmux.conf gdbinit minirc.dfl rc_ssh mc/ini mc/panels.ini)
destinations=(
    "$HOME/.bashrc" "$HOME/.vimrc" "$HOME/.tmux.conf" "$HOME/.gdbinit"
    "$HOME/.minirc.dfl" "$HOME/.ssh/rc" "$config_home/mc/ini" "$config_home/mc/panels.ini"
)

# Vérifier les sources et destinations avant toute installation.
for index in "${!sources[@]}"; do
    [[ -f $script_dir/${sources[index]} ]] || die "fichier manquant : ${sources[index]}"
    [[ ! -d ${destinations[index]} ]] || die "un répertoire occupe ${destinations[index]}"
done

packages=(
    git ca-certificates bash-completion vim vim-pathogen vim-airline vim-syntastic
    pyflakes3 pycodestyle tmux mc gdb minicom jq less ncurses-bin ncurses-term openssh-client sshfs
)

if "$install_packages"; then
    command -v apt-get >/dev/null || die 'apt-get est introuvable.'
    printf 'Installation des dépendances sur %s…\n' "${PRETTY_NAME:-$ID}"
    if (( EUID == 0 )); then
        apt-get update
        apt-get install -y --no-install-recommends "${packages[@]}"
    elif command -v sudo >/dev/null; then
        sudo apt-get update
        sudo apt-get install -y --no-install-recommends "${packages[@]}"
    elif command -v su >/dev/null; then
        printf 'sudo est absent : saisir le mot de passe root pour APT.\n'
        printf -v apt_command 'apt-get update && apt-get install -y --no-install-recommends'
        for package in "${packages[@]}"; do
            printf -v apt_command '%s %q' "$apt_command" "$package"
        done
        su -c "$apt_command"
    else
        die 'relancer depuis un compte root, ou installer sudo/su pour pouvoir utiliser APT.'
    fi
fi

backup_dir=
staged_file=
trap 'if [[ -n $staged_file ]]; then rm -f -- "$staged_file"; fi' EXIT

for index in "${!sources[@]}"; do
    source_file=$script_dir/${sources[index]}
    destination=${destinations[index]}
    mode=644
    [[ ${sources[index]} != rc_ssh ]] || mode=700

    if [[ -f $destination && ! -L $destination ]] && cmp -s -- "$source_file" "$destination"; then
        # Un fichier déjà installé n'a pas besoin d'une nouvelle sauvegarde.
        chmod "$mode" -- "$destination"
        printf 'Déjà installé : %s\n' "$destination"
        continue
    fi

    if [[ -e $destination || -L $destination ]]; then
        if [[ -z $backup_dir ]]; then
            mkdir -p -- "$HOME/.config-backups/chall-tools"
            backup_dir=$(mktemp -d "$HOME/.config-backups/chall-tools/$(date -u +%Y%m%dT%H%M%SZ).XXXXXX")
        fi
        # Les noms des sources permettent aussi de conserver l'arborescence MC.
        backup_file=$backup_dir/${sources[index]}
        mkdir -p -- "$(dirname -- "$backup_file")"
        cp -a -- "$destination" "$backup_file"
        printf 'Sauvegarde : %s -> %s\n' "$destination" "$backup_file"
    fi

    mkdir -p -- "$(dirname -- "$destination")"
    staged_file=$(mktemp "$(dirname -- "$destination")/.chall-tools.XXXXXX")
    install -m "$mode" -- "$source_file" "$staged_file"
    mv -fT -- "$staged_file" "$destination"
    staged_file=
    printf 'Installé : %s\n' "$destination"
done

chmod 700 -- "$HOME/.ssh"
printf '\nInstallation terminée pour %s.\n' "$HOME"
if [[ -n $backup_dir ]]; then
    printf 'Sauvegardes : %s\n' "$backup_dir"
fi
printf 'Ouvrir un nouveau terminal, ou lancer : source ~/.bashrc\n'
printf 'Minicom utilise /dev/ttyUSB0 ; le compte doit avoir accès au port (groupe dialout).\n'

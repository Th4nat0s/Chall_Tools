#!/usr/bin/env bash
# Authorize the repository public key for the current account.
set -euo pipefail
umask 077
die() { printf 'SSH error: %s\n' "$*" >&2; exit 1; }
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
encrypted_key=$script_dir/ssh/authorized_key.pub.enc
if [[ ! -f $encrypted_key ]]; then
    printf 'No encrypted SSH key found: run add-ssh-pubkey.sh to prepare it.\n'
    exit 0
fi
[[ -n ${HOME:-} && $HOME == /* && -d $HOME ]] || die 'invalid HOME.'
command -v openssl >/dev/null || die 'openssl is required.'
command -v ssh-keygen >/dev/null || die 'openssh-client is required.'
work_dir=$(mktemp -d)
trap 'rm -rf -- "$work_dir"' EXIT
printf 'Decrypting the SSH public key: enter its password.\n'
openssl enc -d -aes-256-cbc -pbkdf2 -iter 600000 -md sha256 \
    -in "$encrypted_key" -out "$work_dir/key.pub" || die 'decryption failed; authorized_keys is unchanged.'
awk 'NF { n++; if ($1 !~ /^(ssh-|ecdsa-|sk-)/ || NF < 2) bad=1 }
     END { exit (n != 1 || bad) }' "$work_dir/key.pub" &&
    ssh-keygen -l -f "$work_dir/key.pub" >/dev/null 2>&1 || die 'invalid decrypted public key.'

ssh_dir=$HOME/.ssh
authorized=$ssh_dir/authorized_keys
[[ ! -L $ssh_dir && ! -L $authorized ]] || die '.ssh and authorized_keys must not be symbolic links.'
[[ ! -e $authorized || -f $authorized ]] || die 'authorized_keys must be a regular file.'
install -d -m 700 -- "$ssh_dir"
read -r key_type key_blob _ < <(awk 'NF { print; exit }' "$work_dir/key.pub")
if [[ -f $authorized ]] && awk -v type="$key_type" -v blob="$key_blob" \
    '!/^[[:space:]]*#/ { for (i=1; i<NF; i++) if ($i == type && $(i+1) == blob) found=1 }
     END { exit !found }' "$authorized"; then
    chmod 600 -- "$authorized"
    printf 'SSH key already authorized for %s.\n' "$HOME"
    exit 0
fi

# Stage the replacement on the same filesystem for an atomic rename.
staged_dir=$(mktemp -d "$ssh_dir/.chall-tools.XXXXXX")
trap 'rm -rf -- "$work_dir" "$staged_dir"' EXIT
if [[ -f $authorized ]]; then
    backup=$(mktemp "$ssh_dir/authorized_keys.backup.XXXXXX")
    cat -- "$authorized" > "$backup"
    printf 'SSH backup: %s\n' "$backup"
    cat -- "$authorized" > "$staged_dir/authorized_keys"
    printf '\n' >> "$staged_dir/authorized_keys"
fi
cat -- "$work_dir/key.pub" >> "$staged_dir/authorized_keys"
printf '\n' >> "$staged_dir/authorized_keys"
chmod 600 -- "$staged_dir/authorized_keys"
mv -fT -- "$staged_dir/authorized_keys" "$authorized"
printf 'SSH key authorized for %s.\n' "$HOME"

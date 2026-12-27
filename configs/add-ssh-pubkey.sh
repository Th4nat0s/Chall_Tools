#!/usr/bin/env bash
# Encrypt public keys only; never export a private key.
set -euo pipefail
umask 077

die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
encrypted_key=$script_dir/ssh/authorized_key.pub.enc
work_dir=
trap '[[ -z $work_dir ]] || rm -rf -- "$work_dir"' EXIT

validate_public_key() {
    # One OpenSSH public key, without authorized_keys options or private key data.
    awk 'NF { n++; if ($1 !~ /^(ssh-|ecdsa-|sk-)/ || NF < 2) bad=1 }
         END { exit (n != 1 || bad) }' "$1" &&
        ssh-keygen -l -f "$1" >/dev/null 2>&1
}

case "${1:-}" in
    -h|--help)
        printf 'Usage: bash add-ssh-pubkey.sh /path/to/key.pub\n'
        printf 'AES-256-CBC encryption with OpenSSL; the password is requested in the terminal.\n'
        exit 0
        ;;
    *)
        [[ $# == 1 && $1 == *.pub ]] || die 'usage: bash add-ssh-pubkey.sh /path/to/key.pub'
        command -v openssl >/dev/null || die 'install openssl before encrypting.'
        command -v ssh-keygen >/dev/null || die 'install openssh-client before encrypting.'
        validate_public_key "$1" || die 'exactly one valid OpenSSH public key is required.'
        [[ -r /dev/tty ]] || die 'a terminal is required to enter the password.'
        mkdir -p -- "$script_dir/ssh"
        work_dir=$(mktemp -d "$script_dir/ssh/.encrypt.XXXXXX")
        printf 'Enter and confirm the encryption password in the terminal.\n'
        openssl enc -aes-256-cbc -salt -pbkdf2 -iter 600000 -md sha256 \
            -in "$1" -out "$work_dir/key.enc"
        mv -fT -- "$work_dir/key.enc" "$encrypted_key"
        printf 'Encrypted public key: %s\n' "$encrypted_key"
        ;;
esac

# Encrypted SSH public key

From `configs`, prepare your public key:

```bash
bash add-ssh-pubkey.sh ~/.ssh/id_ed25519_WK.pub
```

OpenSSL asks for your password and confirmation in the terminal without
echoing it. The script validates the public key and writes
`ssh/authorized_key.pub.enc`. Rerunning it replaces the encrypted file only
after successful encryption. Neither the private key nor the password is copied.

Requirements: `openssl` and `openssh-client` (for `ssh-keygen`). Both are
included in the installation scripts.

Format: OpenSSL `enc`, AES-256-CBC with random salt, PBKDF2-HMAC-SHA256,
600,000 iterations. Keep the password for decryption.

Commit and push `ssh/authorized_key.pub.enc` after preparing it. Then run
`bash deploy.sh` on the destination machine, as the account to configure.
Both installation scripts decrypt the key using the password entered in
the terminal and add it to that account's `~/.ssh/authorized_keys`.
Existing entries are preserved, and an existing copy of the key is not added
again. Changed `authorized_keys` files are backed up in `~/.ssh/`.
Directory and file permissions are set to 700 and 600 respectively.

A wrong password or invalid public key stops installation without changing
`authorized_keys`. If no encrypted file is present, key installation is skipped.
No SSH daemon is installed or reconfigured; inbound connections require an
SSH server already running on the destination machine.

To install only the key, run `bash install-ssh-pubkey.sh`.

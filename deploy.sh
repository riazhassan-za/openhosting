#!/usr/bin/env bash
# Sets up a fresh Debian 13 server from your own computer, start to finish.
# Usage: ./deploy.sh <server-address> <private-key-file>
#
# Needs settings.yml here, and the key accepted for root on the server. It always
# leaves SSH open to the internet, key-only, so a VPN problem cannot lock you out.
# Close it afterwards with public_ssh: false, once SSH works over the VPN.
set -euo pipefail
cd "$(dirname "$0")"
server=$1 key=$2
dir=/opt/openselfhosting
admin=$(sed -n 's/^admin_user: *//p' settings.yml)

on() { ssh -i "$key" -o IdentitiesOnly=yes -o BatchMode=yes -o ServerAliveInterval=15 "$@"; }

echo "== First run, as root"
tar --exclude=.git --exclude='vault.yml*' --exclude=.vault-pass -cf - . |
  on "root@$server" "mkdir -p $dir && tar -xf - -C $dir --no-same-owner && chmod 700 $dir && chmod 600 $dir/settings.yml"
on "root@$server" "$dir/bootstrap.sh -e '{\"lock_ssh\": false, \"public_ssh\": true}'"

echo "== Checking that $admin can log in and use sudo"
on "$admin@$server" sudo -n true

echo "== Second run, as $admin, locking SSH to that account"
on "$admin@$server" "sudo $dir/bootstrap.sh -e '{\"lock_ssh\": true, \"public_ssh\": true}'"

echo "== Done. Your devices need these:"
echo "VPN server public key: $(on "$admin@$server" 'sudo wg show wg0 public-key')"
on "$admin@$server" cat /etc/openselfhosting/caddy/ca.crt > ca.crt
echo "Root certificate: saved here as ca.crt"

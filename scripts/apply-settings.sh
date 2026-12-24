#!/usr/bin/env bash
# Sends settings.yml from your computer to the server and applies it.
# Usage: bash scripts/apply-settings.sh <server-address> <private-key-file>
set -euo pipefail
cd "$(dirname "$0")/.."
server=$1 key=$2
dir=/opt/openselfhosting
admin=$(sed -n 's/^admin_user: *//p' settings.yml)

on() { ssh -i "$key" -o IdentitiesOnly=yes -o ServerAliveInterval=15 "$admin@$server" "$@"; }

on "sudo install -m 600 /dev/stdin $dir/settings.yml" < settings.yml
on "sudo $dir/bootstrap.sh"

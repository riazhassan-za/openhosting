#!/usr/bin/env bash
# Installs Ansible and applies site.yml to this server. Safe to run again.
# Extra arguments go to ansible-playbook, e.g. ./bootstrap.sh --check --diff
set -euo pipefail
cd "$(dirname "$0")"

die() { echo "bootstrap: $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "run this as root, or with sudo"
. /etc/os-release
[ "${ID}:${VERSION_ID:-}" = "debian:13" ] || die "this needs Debian 13 (trixie)"
[ -f settings.yml ] || die "copy settings.example.yml to settings.yml and fill it in first"

if ! command -v ansible-playbook >/dev/null; then
  apt-get update
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends ansible
fi

# Passwords are made up here once and kept encrypted. Back up both files: without
# them the data they protect is lost.
if [ ! -f vault.yml ]; then (
  umask 077
  [ -f .vault-pass ] || openssl rand -base64 32 > .vault-pass
  for name in forgejo_db_password forgejo_secret_key forgejo_admin_password; do
    echo "$name: $(openssl rand -hex 24)"
  done | ansible-vault encrypt --vault-password-file .vault-pass --output vault.yml
) fi

exec ansible-playbook --vault-password-file .vault-pass site.yml "$@"

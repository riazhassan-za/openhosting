# openselfhosting

Turns a plain Debian 13 (trixie) server into a private home for the whole
software lifecycle: source control, CI/CD, a container registry and deployments,
all behind a VPN.

**Status: early.**

- **Works today:** the base server, meaning accounts, firewall, SSH lockdown, swap,
  automatic security updates, Podman for running containers, a VPN with
  private DNS, Forgejo for Git, pull requests and the container registry, and a CI
  runner that tests code and builds images. See [Install the server](#install-the-server).
- **Not built yet:** the ready-made project template, security scans, and the INT
  and PROD environments. The
  [developer guide](#developer-guide) is the agreed design for the whole workflow,
  written first so that we build to it.

## Developer guide

> **Partly available.** Today you can clone, push, merge pull requests, and run
> tests and image builds in CI. Security scans, INT and PROD are still to come.
> Remove this note once the steps below have been tested from start to finish.

You write and run code on your own computer. The server stores it, tests it,
builds it and runs it. You never log in to the server to deploy: you merge pull
requests and create tags.

We use **trunk-based development**. There is one long-lived branch, `main`, and it
must always be fit to release. Everyone merges small changes into it often.

The examples use `example.com` for your server's domain and `myapp` in the group
`team` for your project.

### The two environments

Every project gets both.

| Environment | What it is for | What runs there | How it gets there | Address |
|---|---|---|---|---|
| **INT** | Checking that everyone's merged work fits together | Latest `main` | Automatic after every merge | `myapp-int.example.com` |
| **PROD** | Real users | A release that has worked on INT | Tag its commit `v1.4.0` | `myapp.example.com` |

- **Built once.** The image built when you merge to `main` is the exact one that
  runs on INT and then PROD. It is never rebuilt on the way.
- **Kept apart.** Each environment has its own database, storage, settings and
  secrets. Never copy PROD data into INT.

### Set up your computer (once)

1. Install Git and either Podman or Docker, with Compose.
2. Ask an admin for an account on `https://git.example.com`. Sign in and turn on
   two-factor authentication.
3. [Connect to the VPN](#connect-a-device-to-the-vpn), and [install the server's
   root certificate](#trust-the-servers-certificate) so your computer trusts its
   HTTPS addresses.
4. Add your SSH public key under **Settings > SSH / GPG Keys**.
5. Only if you need to pull images: create an access token under
   **Settings > Applications**, then run `podman login git.example.com` and use
   the token as the password.

### Everyday work

**1. Get the code and start a short branch.** Aim to merge it within a day or two.
Git uses port 2222, because port 22 is the server's own login.

```bash
git clone ssh://git@git.example.com:2222/team/myapp.git
cd myapp
git switch -c add-search
```

**2. Run it on your computer.** `compose.yml` starts the app and what it needs, such
as a database. The app builds from the same `Containerfile` the server uses.

```bash
cp .env.example .env      # local settings only, never committed
podman compose up --build # or: docker compose up --build
```

**3. Commit and push.** Add tests for what you changed.

```bash
git add -p
git commit -m "Add search"
git push -u origin add-search
```

**4. Open a pull request** into `main`. CI runs the tests, looks for leaked secrets
and scans for known vulnerabilities. Keep this under 10 minutes, so that merging
often stays easy.

**5. Merge** once the checks pass and someone else has approved it. Nobody pushes
straight to `main`. CI builds the image, INT updates by itself, and CI marks the
commit as working once INT reports healthy. If INT breaks, fix or revert it
before starting new work.

### Unfinished work: feature flags

If a change takes longer than a couple of days, merge it in small pieces and hide
it behind a flag. A flag is an environment variable that is off unless set:

```bash
FEATURE_SEARCH=true
```

Turn it on for yourself in `.env`, then on INT, then on PROD when it is ready.
Delete the flag once the feature is on for everyone.

### Release to PROD

Tag a commit that is working on INT. To release the latest `main`:

```bash
git switch main && git pull
git tag -a v1.4.0 -m "1.4.0"
git push origin v1.4.0
```

The release stops if the commit was never marked as working on INT. Only the
project's release managers can create `v*` tags.

Number versions `MAJOR.MINOR.PATCH`: raise the last for fixes, the middle for new
features and the first for changes that break existing use.

### When something goes wrong

- **A new version will not start:** the server goes back to the previous image by
  itself, on INT and PROD.
- **It starts but misbehaves in PROD:** open the last good version's release run
  under **Actions** and re-run it. That puts its image back. If the problem is
  behind a flag, turning the flag off is quicker.
- **Urgent fix:** fix it on `main` through a normal pull request, check it on INT
  and tag a new version, such as `v1.4.1`. Since `main` is always fit to release,
  there is no separate path.
- **Rolling back does not undo database changes.** Make each change work with the
  previous version too: add first, and remove in a later release.

### What every project needs

| File or feature | Why |
|---|---|
| `Containerfile` | Builds the one image used everywhere |
| `compose.yml` and `.env.example` | Runs the project on your computer |
| `.forgejo/workflows/` | Tests, builds and releases; copy it from the sample project |
| Automated tests | There is no separate QA stage, so these are the safety net |
| A `/healthz` address that returns 200 when ready | Tells the server whether a new version works |
| Settings read from environment variables | Lets one image run on both INT and PROD |

Never commit secrets. Give an admin the values for each environment: they are
stored encrypted and passed to the app as environment variables.

### Write a CI workflow

Put this in `.forgejo/workflows/ci.yml` and change the test command. It tests
every push and pull request, and builds an image from `main` only.

```yaml
on:
  push:
    branches: [main]
  pull_request:
jobs:
  ci:
    runs-on: docker
    steps:
      - uses: actions/checkout@v4
      - run: ./test.sh
      - if: github.ref == 'refs/heads/main'
        env:
          TOKEN: ${{ secrets.REGISTRY_TOKEN }}
        run: |
          registry=${GITHUB_SERVER_URL#https://}
          image=$registry/${{ github.repository }}:${{ github.sha }}
          echo "$TOKEN" | buildah login -u ${{ github.actor }} --password-stdin "$registry"
          buildah build -t "$image" .
          buildah push "$image"
```

- **Registry token:** the automatic job token cannot push images. Create an access
  token with package write access and save it under the project's or group's
  **Settings > Actions > Secrets** as `REGISTRY_TOKEN`. `github.actor` is whoever
  pushed, so replace it with the token owner's name if others push too.
- **What jobs run in:** a container with Node, Git, Buildah, curl and jq. There is
  no Docker, so build images with `buildah`.
- **Limits:** one job at a time, one hour at most, and 3 GB of memory for all of CI.

### Add a project

1. Create the repository from the sample project.
2. Ask an admin to add it to the server's settings and run `sudo ./bootstrap.sh`.
   That creates INT and PROD, with their addresses and databases.
3. Merge a first pull request and check that it appears on INT.

### Who does what

| | Developer | Reviewer | Release manager | Server admin |
|---|---|---|---|---|
| Push branches and open pull requests | yes | yes | yes | |
| Approve pull requests (not your own) | | yes | yes | |
| Create `v*` tags to release to PROD | | | yes | |
| Accounts, secrets, flags, new projects, backups | | | | yes |

One person can hold several roles. These rules prevent mistakes, not sabotage:
anyone who can change a project's workflows could get around them, so give
write access only to people you trust.

## Install the server

You need root on a fresh Debian 13 server (a full VM, not LXC or OpenVZ), an SSH
key, and a rescue console from your provider in case you lock yourself out.

**From your own computer, in one go:** fill in `settings.yml`, then run
`./deploy.sh <server-address> <private-key-file>` in a Bash shell. It does the
steps below and checks your login before locking anything.

**Or on the server, step by step:**

1. Copy this folder to `/opt/openselfhosting` on the server.
2. `cp settings.example.yml settings.yml` and fill it in.
3. Run `./bootstrap.sh`.
4. From your computer, check that you can log in as your `admin_user` with your
   key and that `sudo -v` works. Keep the root session open while you do.
5. Set `lock_ssh: true` in `settings.yml` and run `./bootstrap.sh` again. Root
   and password logins over SSH stop working.

Run `sudo ./bootstrap.sh` again whenever you change `settings.yml` or update this
folder. It changes only what differs.

### Connect a device to the VPN

1. Install [WireGuard](https://www.wireguard.com/install/) on the device and create
   an empty tunnel. It makes a key pair. The private key never leaves the device.
2. On the server, add the device's name, **public** key and an unused address to
   `vpn_devices` in `settings.yml`, then run `sudo ./bootstrap.sh`. It prints the
   server's public key.
3. In the device's tunnel, keep the `PrivateKey` line and fill in the rest:

   ```ini
   [Interface]
   PrivateKey = (already filled in, leave it)
   Address = 10.77.0.2/32

   [Peer]
   PublicKey = (the server's public key)
   Endpoint = (the server's public IP address):51820
   AllowedIPs = 10.77.0.0/24
   ```

4. Tell the device to ask the server for names under your domain. On Windows, run
   this once in PowerShell as administrator, with your own domain:

   ```powershell
   Add-DnsClientNrptRule -Namespace ".example.com" -NameServers "10.77.0.1"
   ```

5. Check that `ssh your-admin-user@10.77.0.1` works. We suggest leaving
   public SSH open as a backup way in: it accepts only your admin account and key.
   To close it anyway, set `public_ssh: false` in `settings.yml` and run
   `sudo ./bootstrap.sh` again. If the VPN then fails, only your provider's rescue
   console can get you in.

Only traffic to the server uses the VPN. To remove a device, delete it from
`vpn_devices` and run `sudo ./bootstrap.sh` again.

### Trust the server's certificate

The server signs its own HTTPS certificates. Each device needs the root
certificate once. It is limited to names under your domain, so it cannot vouch
for any other website.

Copy `/etc/openselfhosting/caddy/ca.crt` from the server and install it as a
trusted root. On Windows, this asks you to confirm:

```powershell
certutil -user -addstore Root ca.crt
```

Firefox may need it added separately, under **Settings > Certificates**.

### First sign-in to Forgejo

The first run makes up a password for `forgejo_admin_name`. Show it with:

```bash
cd /opt/openselfhosting
sudo ansible-vault view --vault-password-file .vault-pass vault.yml | grep admin_password
```

Sign in at `https://git.example.com`. You will be asked to choose a new password
and turn on two-factor authentication. Nobody can sign up by themselves: create
accounts for others under **Site administration**.

### Files to back up

`settings.yml`, `vault.yml` and `.vault-pass` exist only on your server and are
never committed. Keep copies somewhere safe: without them you cannot recover the
data the passwords protect.

### Reboots

After kernel updates the server needs a reboot, which it does not do by itself:
`ls /run/reboot-required` shows whether one is due.

## Why it is built this way

See [docs/decisions.md](docs/decisions.md).

## Licence

Apache-2.0. See [LICENSE](LICENSE).

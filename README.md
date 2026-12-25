# openhosting

Turns a plain Debian 13 (trixie) server into a private home for the whole
software lifecycle: source control, CI/CD, a container registry and deployments.
Everything sits behind a VPN, and you choose which apps to open to the internet.

**Status: early.** It runs on one real server so far.

- **Works today:** the base server, meaning accounts, firewall, SSH lockdown, swap,
  automatic security updates, Podman for running containers, a VPN with
  private DNS, Forgejo for Git, pull requests and the container registry, a CI
  runner that tests, scans and builds, INT and PROD for every project, and a bot that
  proposes dependency updates. Apps can be opened to the internet. See [Install the server](#install-the-server).
- **Not built yet:** monitoring and backups. Until there are
  backups, keep nothing here that you cannot lose.

## Developer guide

You write and run code on your own computer. The server stores it, tests it,
builds it and runs it. You never log in to the server to deploy: you merge pull
requests and create tags.

We use **trunk-based development**. There is one long-lived branch, `main`, and it
must always be fit to release. Everyone merges small changes into it often.
[SDLC.md](SDLC.md) shows the whole path in one diagram.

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
  itself, on INT and PROD, and the CI job fails. The app is down for about half a
  minute while the server gives the new version a chance.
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
| `.forgejo/workflows/` | Tests, builds and releases; copy it from [example-app](example-app) |
| Automated tests | There is no separate QA stage, so these are the safety net |
| Listens on the port in `PORT` (8080 on the server) | The server sends visitors there |
| A `/healthz` address that returns 200 when ready | Tells the server whether a new version works |
| Settings read from environment variables | Lets one image run on both INT and PROD |

The server passes in `APP_ENV` (`int` or `prod`) and, if the project has a database,
`DATABASE_URL`. Files the app must keep go in `/data`. Each app may use up to 512 MB
of memory, plus 256 MB for its database.

Never commit secrets. Give an admin the values for each environment: they are
stored encrypted and passed to the app as environment variables.

### How CI works

[example-app](example-app) is a small working project to copy. It has two workflows:

- **`ci.yml`** checks every pull request: it looks for leaked secrets, runs the tests,
  builds the image and scans it for known vulnerabilities. After a merge to `main` it
  also puts the image on INT, waits until INT is healthy and marks it as tested. The
  list of everything in the image (`sbom`) is attached to the run.
- **`release.yml`** runs when you push a `v*` tag. It puts that commit's tested image
  on PROD, or refuses if there is none.

Jobs run in a container with Node, Git, Buildah, Skopeo, Gitleaks, Syft, Grype, curl
and jq. There is no Docker, so build images with `buildah`. One job runs at a time, for an hour at most,
and all of CI shares 3 GB of memory.

### When a scan fails

- **Leaked secret:** treat it as stolen. Replace it wherever it is used first, even if
  you deleted it in a later commit, because it stays in the history. Then move your
  change to a new branch without that commit. For a false alarm, put the `Fingerprint`
  from the CI output in a file named `.gitleaksignore`.
- **Known vulnerability:** only high and critical ones that already have a fix fail the
  build, so updating the package or the base image normally clears it. If it cannot
  affect you, add the ID from the CI output to `.grype.yaml` and say why:

  ```yaml
  ignore:
    - vulnerability: GHSA-xxxx-xxxx-xxxx # we never open files from users
  ```

New vulnerabilities are found every day, so code that passed yesterday can fail today.
That includes an urgent fix, so keep dependencies up to date.

Each project can change its own workflows, so reviewers should look closely at any
change under `.forgejo/`, or to `.gitleaksignore` or `.grype.yaml`.

### Dependency updates

Every night the `renovate` user looks for newer versions of a project's dependencies,
base images and CI actions, and opens pull requests for them. It waits until a version
is a week old, since hijacked releases are usually caught within days. Review and merge
these like any other pull request.

### Add a project

**In Forgejo:**

1. Create the repository, copy in the files from [example-app](example-app), and set
   `APP` in both workflows to the project's name.
2. Create an access token with package write access. Save it under **Settings >
   Actions > Secrets** as `REGISTRY_TOKEN`. The automatic job token cannot push
   images.
3. Under **Settings > Branches**, protect `main` so nobody pushes to it directly. Turn
   on the status check and require `ci / ci (pull_request)`. Without that, a pull
   request can be merged even when its tests or scans fail.
4. Under **Settings > Tags**, protect `v*` and list your release managers. Without
   this, anyone who can push can release to PROD.
5. Under **Settings > Collaborators**, add `renovate` with write access to get
   pull requests for dependency updates.

**On the server, as admin:**

6. Add the project under `apps` in `settings.yml`. If it has secrets, run
   `sudo ansible-vault edit --vault-password-file .vault-pass vault.yml` and add:

   ```yaml
   app_secrets:
     myapp:
       int:
         API_KEY: value-for-int
       prod:
         API_KEY: value-for-prod
   ```

7. Run `sudo ./bootstrap.sh`, or from your own computer
   `bash scripts/apply-settings.sh <server-address> <private-key-file>`. That creates INT and PROD, with their addresses and
   databases.

Then merge a first pull request and check that it appears on INT. If the repository
belongs to a private organisation, add the `osh-deploy` user to it with read access,
or the server cannot fetch the images.

Taking a project out of `settings.yml` removes its addresses and stops updates, but
leaves its containers and data on the server for you to delete.

### Open an app to the internet

Apps are private unless you say otherwise. Only PROD can be made public; INT and
Forgejo always stay behind the VPN. [EXPOSE_EXTERNAL.md](EXPOSE_EXTERNAL.md) explains
how this works and what to do when it does not.

1. In public DNS, point a name at the server's public address (an `A` record). Use
   the app's own address, such as `myapp.example.com`, or any other name you control.
2. Add it to the app in `settings.yml`, and apply the settings:

   ```yaml
   - name: myapp
     repo: team/myapp
     port: 8100
     public: myapp.example.com
   ```

The server opens ports 80 and 443 and gets a certificate from Let's Encrypt, which
renews by itself. That puts the name in public certificate logs. Remove the line and
apply again to make the app private.

Anyone can then use the app, so it needs its own sign-in and limits if it does
anything that matters. Update it promptly: scans only run when its code changes.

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
steps below and checks your login before locking anything. Get the code first:

```bash
git clone https://github.com/riazhassan-za/openhosting.git
cd openhosting
cp settings.example.yml settings.yml
```

**Or on the server, step by step:**

1. Copy this folder to `/opt/openhosting` on the server.
2. `cp settings.example.yml settings.yml` and fill it in.
3. Run `./bootstrap.sh`.
4. From your computer, check that you can log in as your `admin_user` with your
   key and that `sudo -v` works. Keep the root session open while you do.
5. Set `lock_ssh: true` in `settings.yml` and run `./bootstrap.sh` again. Root
   and password logins over SSH stop working.

Run `sudo ./bootstrap.sh` again whenever you change `settings.yml` or update this
folder. It changes only what differs. If you keep `settings.yml` on your own computer,
`bash scripts/apply-settings.sh <server-address> <private-key-file>` sends it to the
server and does this for you.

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

Copy `/etc/openhosting/caddy/ca.crt` from the server and install it as a
trusted root. On Windows, this asks you to confirm:

```powershell
certutil -user -addstore Root ca.crt
```

Firefox may need it added separately, under **Settings > Certificates**.

### First sign-in to Forgejo

The first run makes up a password for `forgejo_admin_name`. Show it with:

```bash
cd /opt/openhosting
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

GPL-3.0-or-later. See [LICENSE](LICENSE).

## Donate

Tired of being ripped off for basic software that should be free? Send
donations to help fund ad-free/subs-free software for great justice.

Send Bitcoin:

[`bc1qjq3gdr95a8l03devksh927nar95xwymaju67zm`](bitcoin:bc1qjq3gdr95a8l03devksh927nar95xwymaju67zm)

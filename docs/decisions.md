# Decisions

What we chose, why, and what would make us change it. Add new ones at the end of
the right section. How to use the platform is in the [README](../README.md).

## Foundation

- **Debian 13 (trixie).** Its own packages include Podman 5.4 and Ansible 2.19.
  Ubuntu 22.04 was ruled out: its Podman 3.4 has no Quadlet, and its free support
  ends in 2027.
- **A full VM, not LXC or OpenVZ.** WireGuard and containers without root need
  control of the kernel.
- **One server.** Simple and cheap, but a single point of failure, so backups
  matter more. About 6 GB of memory is enough to start.
- **Ansible, run on the server itself.** Safe to run again, and the repository is
  the full record of the setup. `deploy.sh` does the same from your computer.
- **Podman with systemd (Quadlet), not Kubernetes.** One server does not repay
  Kubernetes' upkeep.
- **Images pinned by digest,** so an update is always a deliberate change.
- **GPL-3.0-or-later.** Anyone may use, change and share it, but whoever passes on a
  changed version must share its source under the same terms.

## Security

- **Everything except SSH sits behind a VPN (WireGuard),** unless an app is marked
  `public`. Each device makes its own key and shares only the public half.
- **SSH stays open to the internet as the backup way in,** for one admin account
  with a key, never a password. We closed it once and a VPN fault locked us out.
  `public_ssh: false` closes it, if you have a rescue console you trust.
- **Public apps have their own web server and account, `osh-public`.** The private one
  holds our certificate authority's key and leads to Forgejo. The firewall lets
  `osh-public` reach only DNS, the internet and the public apps, so a break-in there
  does not lead further. *Revisit* a Cloudflare Tunnel if hiding the server's address
  matters: it needs your own domain, and Cloudflare can read the traffic.
- **Three more accounts without login: `osh-platform`, `osh-ci`, `osh-apps`.** A break-in
  through one does not reach the others.
- **Only root can reach the provider's metadata address,** which can hold passwords.
- **Private DNS and our own certificate authority.** This works with any domain,
  even a shared free one where public certificates are impractical. The authority
  can only vouch for names under your domain. *Revisit* with a domain you own at a
  DNS host that supports automatic certificates.
- **Passwords are made on the server** and kept in an encrypted `vault.yml` there.
  They never go in Git.

## Source control and CI

- **Forgejo 15 LTS** covers Git, issues, pull requests, CI and the registry, which
  saves running several products. Supported until July 2027.
- **PostgreSQL 17** is its database, reachable only by Forgejo.
- **No open sign-up, and admins must use two-factor authentication.**
- **CI jobs run in containers without the container socket.** Images are built with
  Buildah, which needs no extra privileges. All of CI shares a cap of 3 GB of memory
  and 3 cores, one job at a time.
- **Only trusted people get write access.** CI runs their code, and an account
  boundary is not a full barrier. *Revisit* if outsiders contribute: give CI its
  own machine.

- **Scans block merging:** Gitleaks for secrets; Syft and Grype for known
  vulnerabilities, but only high and critical ones that have a fix. Failing on
  problems nobody can fix teaches people to ignore the scan.
- **Grype, not Trivy.** Trivy's releases were hijacked in March 2026 to steal secrets
  from CI. It has recovered, but Grype does the same job. All scanners are pinned by
  digest either way.
- **The server downloads the vulnerability list once a day** and shares it with CI
  read-only. Unpacking its 4 GB inside a job took seven minutes.
- **Renovate runs under the CI account** and can only change repositories it has been
  added to. It waits a week before proposing a new version.

## Workflow

- **Trunk-based development.** One long-lived branch, short-lived branches, and
  feature flags for unfinished work.
- **Two environments, INT and PROD.** We dropped DEV and QA to keep it simple and
  save memory. Automated tests are the safety net instead.
- **Build once, promote the same image.** Merging to `main` updates INT. Tagging a
  commit that worked on INT releases it to PROD.
- **The server pulls new images.** CI never holds a login to the server.
- **Our own small deploy script, not Podman's auto-update.** Auto-update can roll
  back too, but then tries the same broken image again at every check. Ours skips it
  until a new one arrives, and reports the result so that CI can fail the job.
- **Release tags must be protected in each project.** The PROD check only asks
  whether the image worked on INT, not who made the tag.

## Left out for now

Kubernetes, high availability, a separate sign-in server, S3 storage (MinIO's
community edition is archived) and email hosting.

## Lessons

- **Never make DNS wait for the VPN in systemd.** Private DNS can start before the
  VPN's address exists and then never answer. Making `dnsmasq` start after
  `wg-quick@wg0` looks right, but WireGuard already waits for DNS. The two block
  each other, the VPN never starts at boot, and with public SSH closed that locks
  everyone out. Instead, the VPN restarts DNS once it is up.
- **Keep a way back in.** Before any reboot that tests network, VPN or SSH changes,
  reopen public SSH or set a timer on the server that will. Check that you can use
  the rescue console before you close public SSH.
- **Registering the CI runner again without its label clears the label,** and CI
  silently stops picking up jobs.

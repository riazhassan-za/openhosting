# Opening an app to the internet

Apps are private by default: you need the VPN to reach them. This explains how to
make an app's PROD site public, and how the server keeps everything else private.

The examples use `example.com` for your server's domain, `203.0.113.10` for its public
address, and `myapp` on port 8100 for your app.

## How it works

The server runs **two separate web servers**. Both are Caddy, but they listen on
different addresses and run under different accounts.

```text
 Visitor on the internet                      Your device on the VPN
           |                                            |
           | ports 80 and 443                           | WireGuard
           v                                            v
+--------------------------- Firewall (nftables) ---------------------------+
           |                                            |
           v                                            v
   203.0.113.10                                 10.77.0.1
+------------------------+                   +------------------------+
| PUBLIC WEB SERVER      |                   | PRIVATE WEB SERVER     |
| caddy-public           |                   | caddy                  |
| account: osh-public    |                   | account: osh-platform  |
| Let's Encrypt          |                   | our own certificates   |
+------------------------+                   +------------------------+
           |                                    |        |         |
           | only this                          |        |         |
           v                                    v        v         v
+------------------------+                   +------+ +-----+ +---------+
| myapp PROD             |<------------------| PROD | | INT | | Forgejo |
| 127.0.0.1:8101         |    same app       | 8101 | | 8100| | 3000    |
+------------------------+                   +------+ +-----+ +---------+
           |
           v
     PROD database
     (only myapp PROD can reach it)
```

There is only one PROD app. Making it public adds a second way in; it does not make a
copy. Releases work exactly as before.

### The two web servers

| | Public | Private |
|---|---|---|
| Service | `caddy-public` | `caddy` |
| Account | `osh-public` | `osh-platform` |
| Listens on | The server's public address | The VPN address, `10.77.0.1` |
| Serves | PROD of apps marked `public` | Forgejo, deploy status, and INT and PROD of every app |
| Certificates | Let's Encrypt, trusted by every browser | Our own authority, trusted only by your devices |
| Settings | `/etc/openselfhosting/public/Caddyfile` | `/etc/openselfhosting/caddy/Caddyfile` |
| Runs | Only while an app is public | Always |

**Why not use one?** The private one can read the key of our certificate authority and
leads to Forgejo. If a web server facing the internet were broken into, neither should
be within reach.

### What happens when someone visits

1. Public DNS turns `myapp.example.com` into the server's public address.
2. The firewall lets ports 80 and 443 through to that address only.
3. The public web server sends plain HTTP visitors to HTTPS, and handles encryption.
4. It passes the request to myapp PROD on `127.0.0.1:8101`, which only programs on the
   server itself can reach.
5. A request for any name it does not serve, such as `git.example.com`, gets nothing.

### What keeps the rest private

Each layer works even if another fails:

- **Settings:** an app is public only if it has a `public` line. There is no such
  setting for INT or Forgejo, and the installer refuses their names.
- **Addresses:** the private web server listens only on the VPN address. Apps listen
  only on `127.0.0.1`.
- **Incoming firewall:** the internet can reach SSH (22), the VPN (51820) and, while an
  app is public, the web ports (80 and 443).
- **Outgoing firewall:** this limits the public web server's account, in case it is
  broken into:

  | From `osh-public` to | Allowed |
  |---|---|
  | PROD of public apps | yes |
  | DNS, and the internet (to get certificates) | yes |
  | INT, PROD of private apps, Forgejo, SSH | no |
  | The private web server and devices on the VPN | no |

- **Accounts:** `osh-public` cannot read other accounts' files, including the key of
  our certificate authority.

A break-in through the app itself is a different matter: the app runs as `osh-apps`,
the same account as your other apps. Keep public apps up to date.

### Names on the VPN

Private DNS sends every name under `example.com` to the VPN address, except public
ones, which it sends to the public address. So with the VPN on or off, you see the same
public site as everyone else.

## Make an app public

**Before you start:** release the app to PROD and check it over the VPN. Anyone will be
able to use it, so if it does anything that matters it needs its own sign-in and
limits on heavy use.

**1. Add a public DNS record** where your domain is managed:

| Type | Name | Value |
|---|---|---|
| `A` | `myapp.example.com` | `203.0.113.10` |

Do not add an `AAAA` record: only IPv4 is served. The name can be the app's own
address, as here, or any other name you control, such as `www.example.org`.

**2. Wait until it works.** This must show the server's public address:

```bash
nslookup myapp.example.com 1.1.1.1
```

Do not skip this. Without the record, no certificate can be issued. If you looked the
name up before it existed, the old answer can linger for an hour or so.

**3. Add the `public` line** to the app in `settings.yml`:

```yaml
apps:
  - name: myapp
    repo: team/myapp
    port: 8100
    public: myapp.example.com
```

**4. Apply the settings.** On the server, run `sudo ./bootstrap.sh` in
`/opt/openselfhosting`. Or, from your own computer:

```bash
bash scripts/apply-settings.sh <server-address> <private-key-file>
```

This opens the web ports, starts the public web server and fetches the certificate,
which later renews by itself. The certificate puts the name in public logs, so do not
choose a name that gives away a secret.

**5. Check it** from a phone with Wi-Fi and the VPN off:

- `https://myapp.example.com` opens without a warning.
- `https://git.example.com` does not open.

## Change the address, or make the app private again

- **Change it:** add the new DNS record first, wait until it works, then change the
  `public` line and apply. The old address stops working.
- **Make it private:** remove the `public` line and apply. If no other app is public,
  the public web server stops and the web ports close. Then delete the DNS record.

Neither changes the app or its data.

## When something goes wrong

| What you see | Likely cause |
|---|---|
| The name is not found | The DNS record is missing or too new. Repeat step 2 |
| A certificate or connection error | No certificate yet. Check the DNS record, then the log below |
| Error 502 | The app is not running in PROD. Has it been released? |
| It works for you but nobody else | You are seeing the private site over the VPN. Is the `public` line applied? |
| The installer refuses the name | It is a private name, is used twice, or is not all lowercase |

To see the public web server's log, on the server:

```bash
sudo journalctl _UID=$(id -u osh-public) -n 50 --no-pager
```

Let's Encrypt limits how many certificates a domain can get each week. If you use a
free name under a shared domain, you share that limit with strangers. A domain of your
own avoids it.

## Where this lives in the code

| Part | File |
|---|---|
| Public web server | `roles/public` |
| Private web server | `roles/caddy` |
| Firewall rules | `roles/base/templates/nftables.conf.j2` |
| Private DNS | `roles/vpn/templates/dnsmasq.conf.j2` |
| Why it was built this way | [docs/decisions.md](docs/decisions.md) |

# From your computer to PROD

How a change travels through the system, and who does what. The
[developer guide](README.md#developer-guide) has the commands.

```text
+-- 1. LOCAL DEV: your computer ---------------------------------------------+
| Developer: edit code on a short branch                                     |
| Podman or Docker Compose: runs the app and its database locally            |
| Git: commit and push                                                       |
+----------------------------------------------------------------------------+
          |
          |  git push and pull request, through the VPN (WireGuard)
          v
+-- 2. CHECK: the server ----------------------------------------------------+
| Forgejo: stores the code, shows the pull request, starts CI                |
|    |                                                                       |
|    v                                                                       |
| CI runner:  Gitleaks ---> tests ---> Buildah ------> Syft + Grype          |
|             (secrets)                (build image)   (known holes)         |
|                                                                            |
| Any failure: merge refused, back to step 1                                 |
+----------------------------------------------------------------------------+
          |
          |  Reviewer approves, developer merges into main
          v
+-- 3. INT: automatic after every merge -------------------------------------+
| CI runner: repeats the checks, builds the image, pushes it as :int         |
|    |                                                                       |
|    v                                                                       |
| Forgejo registry <--- pulls every 15 s --- Deploy script                   |
|                                               |                            |
|                                               v                            |
| User --- VPN ---> Caddy (HTTPS) ---> myapp-int ---> INT database           |
|                                                                            |
| Healthy:     CI marks the image as tested                                  |
| Not healthy: the old image comes back and the CI job fails                 |
+----------------------------------------------------------------------------+
          |
          |  Developer checks the change on INT
          |  Release manager pushes a tag, such as v1.4.0
          v
+-- 4. PROD: only when tagged -----------------------------------------------+
| CI runner: was this commit marked as tested on INT?                        |
|    |                          |                                            |
|    | yes                      | no                                         |
|    v                          v                                            |
| copies the same image      release refused, PROD unchanged                 |
| to :prod, no rebuild                                                       |
|    |                                                                       |
|    v                                                                       |
| Forgejo registry <--- pulls every 15 s --- Deploy script                   |
|                                               |                            |
|                                               v                            |
| User --- VPN ---> Caddy (HTTPS) ---> myapp -------> PROD database          |
|                                                                            |
| Not healthy: the old image comes back and the CI job fails                 |
+----------------------------------------------------------------------------+
```

Everything from step 2 on runs on the one server. Forgejo and the apps are reachable
only through the VPN, except a PROD app marked `public`; the admin's SSH login also
works without it. INT and PROD have
separate databases, settings and secrets.

Merges are refused, and tags limited to release managers, only once `main` and `v*`
are protected in the project: see [Add a project](README.md#add-a-project).

Every night, Renovate also opens pull requests for dependency updates in projects it
has been added to. They enter at step 2 like any other change.

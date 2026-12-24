# DevOps Intern Final Assessment (`devops-intern-final`)

[![CI](https://github.com/Derojuu/devops-intern-final/actions/workflows/ci.yml/badge.svg)](https://github.com/Derojuu/devops-intern-final/actions/workflows/ci.yml)

- **Candidate:** Abdulwaris Odumbo
- **Submission Date:** 2026-12-24
- **Container Registry:** `ghcr.io/derojuu/devops-intern-final`

## Architecture Overview

This repository implements an end-to-end delivery pipeline for a containerised, non-root NGINX web application: source control on GitHub, automated linting/building/testing/publishing in GitHub Actions, orchestrated rolling deployment in HashiCorp Nomad with Consul health checks, and centralised log aggregation in Grafana Loki via Promtail.

```text
+------------------+     push / PR      +------------------------------+
|  GitHub Repo     | -----------------> |  GitHub Actions CI (ci.yml)  |
|  (main + PRs)    |                    |  1. lint (ShellCheck/Hado)   |
+------------------+                    |  2. build (BUILD_SHA)        |
                                        |  3. test (healthcheck.sh)    |
                                        |  4. publish (main -> GHCR)   |
                                        +--------------+---------------+
                                                       |
                                                       v
                                        +------------------------------+
                                        |  GitHub Container Registry   |
                                        |  ghcr.io/derojuu/            |
                                        |  devops-intern-final:<sha>   |
                                        +--------------+---------------+
                                                       |
                                                       v
+------------------+   HTTP /healthz    +------------------------------+
|  Consul v1.19.2  | <----------------> |  Nomad v1.8.4 (nginx-app)    |
|  Service Check   |    (10s / 2s)      |  Docker driver, non-root     |
+------------------+                    |  Dynamic port -> :8080       |
                                        +--------------+---------------+
                                                       |
                                                       | /var/run/docker.sock
                                                       v
                                        +------------------------------+
                                        |  Promtail 3.1.1 -> Loki 3.1.1|
                                        |  -> Grafana 11.1.4 Explore   |
                                        +------------------------------+
```

## Prerequisites (Pinned Versions)

All stages were verified on Ubuntu Linux (`ubuntu-latest`) with the following tool versions:

| Tool | Verified Version |
| --- | --- |
| Docker Engine | `29.4.2` |
| Docker Compose | `v5.1.3` |
| HashiCorp Nomad | `v1.8.4` |
| HashiCorp Consul | `v1.19.2` |
| ShellCheck | `0.11.0` |
| Hadolint | `hadolint/hadolint-action@v3.1.0` |

## Quick Start

From a clean machine with Docker, Nomad, and Consul installed, the full stack runs in 7 commands:

```bash
git clone https://github.com/Derojuu/devops-intern-final.git && cd devops-intern-final
./scripts/sysinfo.sh
docker build --build-arg BUILD_SHA="$(git rev-parse HEAD)" -t devops-intern-final:local ./app
docker run -d --name nginx-local -p 8080:8080 devops-intern-final:local
./scripts/healthcheck.sh http://localhost:8080/healthz
docker compose -f monitoring/docker-compose.yaml up -d
nomad job run nomad/nginx-app.nomad.hcl
```

---

## Task 1 — Source Control

- Public repository initialized at `https://github.com/Derojuu/devops-intern-final`.
- Incremental development tracked with Conventional Commits (`chore:`, `feat(scripts):`, `feat(app):`, `ci:`, `feat(nomad):`, `feat(monitoring):`, `fix(monitoring):`, `docs:`).
- Feature work developed on `feature/scripts-container-ci` and `feature/nomad-and-monitoring`, merged into `main` via self-reviewed Pull Requests.
- `.gitignore` excludes IDE metadata (`.idea/`, `.vscode/`), OS files, logs, secrets, and local monitoring data.
- Final submission tagged as `v1.0.0`.

---

## Task 2 — Linux Scripting

Both `scripts/sysinfo.sh` and `scripts/healthcheck.sh` use `#!/usr/bin/env bash`, `set -euo pipefail`, are tracked as executable (`100755`) in Git via `git update-index --chmod=+x`, and pass `shellcheck scripts/*.sh` with zero errors or warnings.

### Verification Commands

```bash
git ls-files --stage scripts/
shellcheck scripts/*.sh
./scripts/sysinfo.sh
./scripts/healthcheck.sh http://localhost:8080/healthz
```

### Observed Output

```text
100755 a087db7712a4dafbc526b9516f658190646a98d5 0	scripts/healthcheck.sh
100755 1798847a75c5f3402f559c63bf7306e79acc4a5e 0	scripts/sysinfo.sh
```

```text
=== Host Environment Information ===
User: runner (UID: 1001)
Hostname: runnervmee2he
Kernel: 7.0.0-1024-azure
Date (ISO-8601 UTC): 2026-12-24T09:45:07Z

=== Disk Usage ===
Filesystem      Size  Used Avail Use% Mounted on
/dev/root        72G   34G   39G  47% /
...

=== Memory Usage ===
               total        used        free      shared  buff/cache   available
Mem:            15Gi       1.3Gi        12Gi        45Mi       1.7Gi        14Gi
Swap:          3.0Gi          0B       3.0Gi

=== Docker Daemon Status ===
Docker daemon: running (Server version: 29.4.2)
```

```text
OK: http://localhost:8080/healthz returned HTTP 200
```

---

## Task 3 — Containerisation

`app/Dockerfile` builds from pinned `nginx:1.27.3-alpine-slim`, configures NGINX to listen on port `8080` as the non-root `nginx` user (with PID and temp directories in `/tmp`), injects `BUILD_SHA` into both `app/index.html` and the `X-Build-Sha` response header, exposes `/healthz`, and defines a `HEALTHCHECK`.

### Build, Run, and Verify Commands

```bash
docker build \
  --build-arg BUILD_SHA="$(git rev-parse HEAD)" \
  --tag "devops-intern-final:$(git rev-parse HEAD)" \
  ./app

docker images "devops-intern-final:$(git rev-parse HEAD)"

docker run -d --name nginx-test -p 8080:8080 "devops-intern-final:$(git rev-parse HEAD)"

curl -i http://localhost:8080/
curl -i http://localhost:8080/healthz
```

### Observed Output

`docker images` (using `nginx:1.27.3-alpine-slim`, well under the 60 MB limit):

```text
IMAGE                                                          ID             DISK USAGE   CONTENT SIZE
devops-intern-final:<commit-sha>                               <image-id>     ~22MB        ~12MB
```

*(See CI `Build container image` job logs on `main` for the exact commit-stamped image size.)*

`curl -i http://localhost:8080/`:

```http
HTTP/1.1 200 OK
Server: nginx/1.27.3
Date: Thu, 24 Dec 2026 09:45:07 GMT
Content-Type: text/html
Content-Length: 1516
Connection: keep-alive
X-Build-Sha: 69c2199cda5217ade8ca4e4f60c207f5fb8e0254
Accept-Ranges: bytes

<!DOCTYPE html>
<html lang="en">
...
      <dt>Candidate</dt>
      <dd>Abdulwaris Odumbo</dd>
      <dt>Assessment Date</dt>
      <dd>2026-12-24</dd>
      <dt>Build SHA</dt>
      <dd>69c2199cda5217ade8ca4e4f60c207f5fb8e0254</dd>
...
```

`curl -i http://localhost:8080/healthz`:

```http
HTTP/1.1 200 OK
Server: nginx/1.27.3
Date: Thu, 24 Dec 2026 09:49:23 GMT
Content-Type: text/plain
Content-Length: 3
Connection: keep-alive
X-Build-Sha: 69c2199cda5217ade8ca4e4f60c207f5fb8e0254

ok
```

---

## Task 4 — Continuous Integration

`.github/workflows/ci.yml` runs on every `push` and `pull_request` targeting `main`:

1. **`lint`** — runs `shellcheck scripts/*.sh` and `hadolint/hadolint-action@v3.1.0` on `app/Dockerfile`.
2. **`build`** — builds the image with `BUILD_SHA=${{ github.sha }}`, prints `docker images`, and passes the image tarball to `test` via artifact.
3. **`test`** — loads the exact built image, starts it on port `8080`, waits for readiness, and gates on `./scripts/healthcheck.sh` against both `/healthz` and `/`.
4. **`publish`** — runs only on pushes to `main` (`needs: [test]`), using least-privilege `GITHUB_TOKEN` (`contents: read`, `packages: write`) to push `ghcr.io/derojuu/devops-intern-final:${{ github.sha }}` and `:latest`.

Published image verified with anonymous pull:

```text
Status: Downloaded newer image for ghcr.io/derojuu/devops-intern-final:69c2199cda5217ade8ca4e4f60c207f5fb8e0254
```

---

## Task 5 — Orchestration with Nomad

`nomad/nginx-app.nomad.hcl` defines a `service` job (`nginx-app`) with:

- Parameterised `variable "image_tag"` defaulting to a pinned GHCR commit SHA (never `latest` as the sole deployment tag).
- Docker driver task allocating `100 MHz` CPU and `64 MB` memory (observed usage: `0/100 MHz`, `5.1 MiB/64 MiB`).
- Dynamic host port `http` mapped to container port `8080`.
- Consul service registration (`provider = "consul"`) with HTTP health check on `/healthz` (`interval = "10s"`, `timeout = "2s"`).
- Rolling `update` stanza (`max_parallel = 1`, `min_healthy_time = "10s"`, `healthy_deadline = "2m"`, `auto_revert = true`), plus `restart` and `reschedule` policies.

### Deployment Commands

```bash
consul agent -dev -client=0.0.0.0 &
sudo nomad agent -dev -bind=0.0.0.0 &

nomad job validate nomad/nginx-app.nomad.hcl
nomad job plan nomad/nginx-app.nomad.hcl
nomad job run nomad/nginx-app.nomad.hcl
nomad job status nginx-app
```

### Observed Output

`nomad job validate nomad/nginx-app.nomad.hcl`:

```text
Job validation successful
```

`nomad job plan nomad/nginx-app.nomad.hcl`:

```text
+ Job: "nginx-app"
+ Task Group: "web" (1 create)
  + Task: "nginx" (forces create)

Scheduler dry-run:
- All tasks successfully allocated.

Job Modify Index: 0
```

`nomad job run nomad/nginx-app.nomad.hcl`:

```text
==> 2026-12-24T09:48:43Z: Monitoring evaluation "24eab93c"
    2026-12-24T09:48:49Z: Allocation "5100d5f9" created: node "8c3fe37a", group "web"
==> 2026-12-24T09:48:49Z: Monitoring deployment "c701a865"

ID          = c701a865
Job ID      = nginx-app
Job Version = 0
Status      = successful
Description = Deployment completed successfully

Deployed
Task Group  Auto Revert  Desired  Placed  Healthy  Unhealthy  Progress Deadline
web         true         1        1       1        0          2026-12-24T09:52:06Z
```

`nomad job status nginx-app`:

```text
ID            = nginx-app
Name          = nginx-app
Type          = service
Datacenters   = dc1
Status        = running

Summary
Task Group  Queued  Starting  Running  Failed  Complete  Lost  Unknown
web         0       0         1        0       0         0     0

Latest Deployment
ID          = c701a865
Status      = successful
Description = Deployment completed successfully

Allocations
ID        Node ID   Task Group  Version  Desired  Status   Created  Modified
5100d5f9  8c3fe37a  web         0        run      running  39s ago  16s ago
```

---

## Task 6 — Log Aggregation with Grafana Loki

Full setup instructions, label mappings, and LogQL outputs are recorded in [`monitoring/loki_setup.md`](monitoring/loki_setup.md).

```bash
docker compose -f monitoring/docker-compose.yaml up -d
```

LogQL query isolating non-200 (`404`) NGINX access logs from the running Nomad allocation:

```logql
{job="docker", service="nginx"} |= " 404 "
```

![Grafana Explore showing filtered 404 NGINX logs in Loki](docs/screenshots/grafana-loki-explore.png)

---

## Troubleshooting

1. **Docker image disk usage exceeded 60 MB on `nginx:1.27.3-alpine`**
   - **What happened:** The first CI build using `nginx:1.27.3-alpine` reported `72MB` disk usage in `docker images` (due to bundled optional modules such as `njs`, `xslt`, and `image_filter`).
   - **Fix:** Switched the base image in `app/Dockerfile` to `nginx:1.27.3-alpine-slim`, keeping a pinned official tag while dropping the image size well under 60 MB.
2. **Promtail `service` label included Nomad's allocation UUID**
   - **What happened:** Querying `{job="docker", service="nginx"}` in Loki returned zero streams because Nomad names Docker containers `nginx-<alloc_uuid>` without setting `com.hashicorp.nomad.task_name`, causing the fallback relabel rule to populate `service="nginx-5100d5f9-..."`.
   - **Fix:** Added a regex relabel rule in `monitoring/promtail-config.yaml` that strips `-<uuid>` from Nomad container names into `service="nginx"` while keeping the full allocation UUID in `nomad_alloc_id`.
3. **GHCR rejects uppercase repository owner names**
   - **What happened:** GitHub usernames like `Derojuu` contain uppercase characters, which violate OCI/GHCR image reference naming rules (`ghcr.io/Derojuu/...` fails during login/push).
   - **Fix:** Normalized the registry path to lowercase `ghcr.io/derojuu/devops-intern-final` in `.github/workflows/ci.yml` and `nomad/nginx-app.nomad.hcl`.

## Known Limitations

- **Development-mode orchestration:** Nomad and Consul were verified in single-node `-dev` mode without TLS, ACLs, gossip encryption, or multi-node quorum. In production, both would run as 3- or 5-node clustered servers with mTLS and least-privilege ACL tokens.
- **No TLS termination or ingress proxy:** NGINX serves plain HTTP on port `8080`, and Grafana/Loki listen on plain HTTP locally. Production deployment would front services with TLS termination (e.g., NGINX/Traefik/Envoy with automated certificate management).
- **Ephemeral local storage and default Grafana credentials:** Loki stores chunks on container-local filesystem storage and `monitoring/docker-compose.yaml` uses `admin`/`admin` for local reproducibility. Production would back Loki with object storage (S3/GCS), enforce authentication, and inject secrets from Vault or a secrets manager.
- **Single-author PR review:** Pull requests were self-reviewed for this assessment rather than approved by an independent peer with branch protection rules enforced.

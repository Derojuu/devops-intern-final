# Grafana Loki Log Aggregation Setup

This document records how the Loki, Promtail, and Grafana stack was deployed, how labels were configured for Docker and Nomad allocations, the LogQL queries used to verify ingestion, and issues encountered during setup.

## 1. Starting the Stack

From the repository root:

```bash
docker compose -f monitoring/docker-compose.yaml up -d
```

Verify all three services are running (`docker compose -f monitoring/docker-compose.yaml ps`):

```text
NAME       IMAGE                    COMMAND                  SERVICE    CREATED          STATUS          PORTS
grafana    grafana/grafana:11.1.4   "/run.sh"                grafana    29 seconds ago   Up 28 seconds   0.0.0.0:3000->3000/tcp, [::]:3000->3000/tcp
loki       grafana/loki:3.1.1       "/usr/bin/loki -conf…"   loki       33 seconds ago   Up 28 seconds   0.0.0.0:3100->3100/tcp, [::]:3100->3100/tcp
promtail   grafana/promtail:3.1.1   "/usr/bin/promtail -…"   promtail   29 seconds ago   Up 28 seconds
```

Confirm Loki and Grafana readiness:

```bash
curl -fsS http://localhost:3100/ready
curl -fsS http://localhost:3000/api/health
```

Add Loki as a Grafana datasource (either via the Grafana UI at `http://localhost:3000` using `admin` / `admin`, or via the HTTP API):

```bash
curl -fsS -X POST http://admin:admin@localhost:3000/api/datasources \
  -H "Content-Type: application/json" \
  -d '{"name":"Loki","type":"loki","url":"http://loki:3100","access":"proxy","isDefault":true}'
```

## 2. Label Set Applied by Promtail

`monitoring/promtail-config.yaml` discovers containers via `docker_sd_configs` against `/var/run/docker.sock` and applies the `docker: {}` pipeline stage. The relabeling rules attach the following labels:

| Label | Source | Example Value |
| --- | --- | --- |
| `job` | Static target label | `docker` |
| `container` | `__meta_docker_container_name` (leading `/` stripped) | `nginx-fdf89789-99e8-b1ce-cade-a44a93eeae52` |
| `nomad_alloc_id` | `__meta_docker_container_label_com_hashicorp_nomad_alloc_id` | `fdf89789-99e8-b1ce-cade-a44a93eeae52` |
| `service` | Compose service label, or Nomad task prefix stripped of `-<uuid>` | `nginx` |

Verified against Loki's label endpoints:

```bash
curl -s http://localhost:3100/loki/api/v1/labels | jq .
```

```json
{
  "status": "success",
  "data": [
    "container",
    "job",
    "nomad_alloc_id",
    "service",
    "service_name"
  ]
}
```

```bash
curl -s http://localhost:3100/loki/api/v1/label/service/values | jq .
```

```json
{
  "status": "success",
  "data": [
    "grafana",
    "loki",
    "nginx",
    "promtail"
  ]
}
```

## 3. LogQL Queries and Observed Results

Traffic was generated against the running Nomad NGINX allocation, including deliberate requests to missing paths (`/missing-page`, `/does-not-exist`, `/admin-test`):

```bash
curl -s "http://${ALLOC_ADDR}/" >/dev/null
curl -s "http://${ALLOC_ADDR}/healthz" >/dev/null
curl -s "http://${ALLOC_ADDR}/missing-page" >/dev/null
curl -s "http://${ALLOC_ADDR}/does-not-exist" >/dev/null
curl -s "http://${ALLOC_ADDR}/admin-test" >/dev/null
```

### Query 1: All NGINX Access Logs

```logql
{job="docker", service="nginx"}
```

Observed sample via Loki HTTP API (`GET /loki/api/v1/query_range`):

```json
{
  "stream": {
    "container": "nginx-fdf89789-99e8-b1ce-cade-a44a93eeae52",
    "job": "docker",
    "nomad_alloc_id": "fdf89789-99e8-b1ce-cade-a44a93eeae52",
    "service": "nginx",
    "service_name": "nginx"
  },
  "values": [
    ["1798106019373400420", "172.17.0.1 - - [24/Dec/2026:09:53:39 +0000] \"GET /healthz HTTP/1.1\" 200 3 \"-\" \"Consul Health Check\""],
    ["1798106009193702598", "172.17.0.1 - - [24/Dec/2026:09:53:29 +0000] \"GET / HTTP/1.1\" 200 1516 \"-\" \"curl/8.18.0\""],
    ["1798106009189754206", "172.17.0.1 - - [24/Dec/2026:09:53:29 +0000] \"GET /admin-test HTTP/1.1\" 404 153 \"-\" \"curl/8.18.0\""]
  ]
}
```

### Query 2: Isolate Non-200 (`404`) NGINX Access Logs

```logql
{job="docker", service="nginx"} |= " 404 "
```

Observed result:

```json
{
  "stream": {
    "container": "nginx-fdf89789-99e8-b1ce-cade-a44a93eeae52",
    "job": "docker",
    "nomad_alloc_id": "fdf89789-99e8-b1ce-cade-a44a93eeae52",
    "service": "nginx",
    "service_name": "nginx"
  },
  "values": [
    ["1798106009189754206", "172.17.0.1 - - [24/Dec/2026:09:53:29 +0000] \"GET /admin-test HTTP/1.1\" 404 153 \"-\" \"curl/8.18.0\""],
    ["1798106009185775272", "172.17.0.1 - - [24/Dec/2026:09:53:29 +0000] \"GET /does-not-exist HTTP/1.1\" 404 153 \"-\" \"curl/8.18.0\""],
    ["1798106009181581505", "172.17.0.1 - - [24/Dec/2026:09:53:29 +0000] \"GET /missing-page HTTP/1.1\" 404 153 \"-\" \"curl/8.18.0\""]
  ]
}
```

### Grafana Explore Verification

![Grafana Explore showing filtered 404 NGINX logs from Loki](../docs/screenshots/grafana-loki-explore.png)

## 4. Issues Encountered and Resolutions

1. **Nomad container name leaked allocation UUID into the `service` label**
   - **Symptom:** Initial LogQL query `{job="docker", service="nginx"}` returned zero streams, while `/loki/api/v1/label/service/values` showed `nginx-5100d5f9-a07d-c065-574a-166fdda6fd26`.
   - **Root Cause:** Nomad's Docker driver sets `com.hashicorp.nomad.alloc_id` on containers but does not set `com.hashicorp.nomad.task_name`; the fallback relabel rule copied the full container name `/nginx-<alloc_id>` into `service`.
   - **Resolution:** Added a relabeling rule in `monitoring/promtail-config.yaml` to strip the `-<uuid>` suffix from Nomad container names into `service` (`nginx`) while preserving the full UUID in `nomad_alloc_id`.
2. **Container log discovery without host log-path coupling**
   - **Symptom:** Scraping `/var/lib/docker/containers/*/*.log` directly requires host-specific path permissions and extra JSON parsing.
   - **Resolution:** Used Promtail's `docker_sd_configs` via read-only `/var/run/docker.sock` mount paired with the `docker: {}` pipeline stage, which automatically discovers both Docker Compose services and Nomad Docker allocations.

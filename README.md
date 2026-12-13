# Sentinel

A Go API gateway for UC13, ECS Blue-Green Deployment with Alarm-Based Auto Rollback. Sentinel routes requests to three mock APIs. An isolated faulty release keeps its health endpoint working while two real routes fail, allowing CloudWatch target error alarms to stop CodeDeploy and restore the previous release.

The application is deployed to a dedicated AWS demo environment. All routes, version headers and secret-injected admin access pass live smoke tests. The private source repository is [ayushi-work/sentinel-uc13](https://github.com/ayushi-work/sentinel-uc13), branch demo. The GitHub connection is AVAILABLE, but the Source action cannot retrieve the private repository despite its branch and exact commit being verified through GitHub. Build/deployment and the automatic rollback demonstration remain blocked on effective repository access. See [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) for verified evidence and current gates.

## Run locally

Requires Go 1.26.12 (automatically downloaded by Go 1.21+ when needed) and Python 3. Production images use Go 1.26.12. The application uses only the standard library, so no go.sum is necessary.

```sh
make test lint integration
```

Integration builds actual binaries, starts three loopback mock services, checks a stable release and a wrong-port release, tests protected admin access and sends SIGTERM. Processes are cleaned up automatically. With Docker running, `make container-test` builds and tests isolated stable/fault releases and restores the stable image before removing its test containers. Set SENTINEL_TEST_PLATFORM=linux/amd64 to exercise the Fargate architecture.

With a working Docker engine and Compose v2, run these commands.

```sh
cp .env.example .env
# Replace ADMIN_TOKEN with a random local value in .env.
make up smoke
curl http://127.0.0.1:8080/version
make down
```

For the isolated local failure fixture, use the following commands.

```sh
docker compose -f compose.yaml -f compose.fault.yaml up --build -d --wait
EXPECT_FAULT=true make smoke
docker compose -f compose.yaml -f compose.fault.yaml down
```

Only the gateway publishes a port, bound to loopback. Containers run as UID 10001, with read-only filesystems and no added capabilities. `/gateway healthcheck` needs no shell or curl. Native and linux/amd64 image builds and Compose smoke tests have been executed. The final amd64 run also passed the k6 constant-arrival-rate load test and fixable HIGH/CRITICAL image scan gates. The local restoration test explicitly redeploys the stable image. AWS automatic rollback is still pending the source connection authorization.

## API and configuration

| Variable | Setting |
|---|---|
| PORT | 8080 |
| APP_VERSION | Git SHA in cloud, local version during development |
| USERS_UPSTREAMS, PRODUCTS_UPSTREAMS, ORDERS_UPSTREAMS | Required comma-separated HTTP(S) origins without credentials, paths or queries |
| UPSTREAM_TIMEOUT | 3s, positive and at most 20s |
| RATE_LIMIT_RPS / RATE_LIMIT_BURST | 100 / 200, per gateway task |
| ADMIN_TOKEN | Bearer secret for GET /admin/status, empty disables access |
| LOG_LEVEL | info, debug, warn or error |

GET `/health` reports process readiness and GET `/version` reports the release. GET `/users`, `/products`, `/orders` and their child paths proxy to their corresponding backend. POST `/orders` is a stateless mock echo. Unknown routes return 404. Upstream connection failures return 502, timeouts return 504, oversized request bodies return 413, and rate limits return 429 with Retry-After. Every response carries a generated request ID and gateway version. GET `/admin/status` requires the bearer token and returns only route names and version.

Logs omit bodies, tokens, raw paths and query values. Incoming forwarding headers are replaced. Authorization is consumed by the gateway and never forwarded to mocks. No per-client identity is inferred from untrusted headers.

## Architecture and deployment

Read [architecture](docs/architecture.md), [security](docs/security.md), [cloud setup](docs/cloud-setup.md), [runbook](docs/runbook.md), [cost](docs/cost.md), [rubric map](docs/rubric.md), and [viva notes](docs/viva.md).

Terraform modules cover the VPC, SGs, registry, compute, observability and pipeline. Both bootstrap and runtime configurations pin Terraform 1.16.1 and AWS provider 6.75.0 with lockfiles. Source is in Terraform's JSON configuration format (`main.tf.json`), supported directly by the CLI. Example configuration files contain placeholders, never account credentials.

Pipeline flow is GitHub connection → CodeBuild tests and scanners → immutable ECR digest → CodeDeployToECS canary → CloudWatch alarm-driven rollback. Bootstrap and pipeline use the same task template. `deploy/release.json` carries release-specific upstreams. Images retain immutable SHA tags and tagged rollback versions are not expired automatically. A retry of an existing SHA fails explicitly until provenance is reviewed.

## Known limits

CloudWatch rollback applies during the active CodeDeploy monitoring window. It requires real load and has metric publication delays. The five-minute canary must be proven sufficient in the target account, or increased before the failure demo. A failed deployment can generate failed user requests even when automatic recovery succeeds.

The demo uses one NAT gateway and one task per backend. These are availability trade-offs. Set egress_mode to `ha` and backend_count to 2 for the larger topology, or choose endpoint-only egress after pricing it. Gateway count defaults to two. Autoscaling is deferred to keep the rollback experiment stable. The token bucket is per process, so adding replicas increases aggregate quota. Cloud Map DNS is resolved on new connections and persistent connections may outlive DNS TTL, so DNS does not provide strict round robin. Explicit URL lists do provide round robin. External TLS needs an issued ACM certificate and a DNS record under your control. Internal ALB-to-task traffic uses HTTP. No real auth system, payments, database or CDN is included.

The original handoff is preserved in [AGENT_HANDOFF.md](AGENT_HANDOFF.md). Evidence requirements are tracked in [evidence/README.md](evidence/README.md).

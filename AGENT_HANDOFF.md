# Sentinel — implementation handoff

**Project:** Mini Cloudflare / self-healing API gateway  
**Assignment:** UC13 — ECS Blue-Green Deployment with Alarm-Based Auto Rollback  
**Problem statement:** Build a resilient API gateway that detects faulty releases and automatically rolls them back.  
**Target:** A reproducible, demonstrable solution aligned with all 70 rubric marks.  
**Status:** Specification, not implemented or deployed.  
**Audience:** Autonomous coding agent working in the project repository.

## 1. Agent operating instructions

Implement the repository in phases, beginning with local application tests and ending with real AWS evidence. Inspect existing files before making changes; preserve unrelated work. Make small meaningful commits on feature branches. Maintain `IMPLEMENTATION_STATUS.md` with phase, completed tests, blockers, pending actions and evidence paths. Do not claim a test or deployment succeeded without actual output. Do not fabricate AWS screenshots, costs, logs or notifications.

Use the user's existing AWS account/profile, GitHub repository and domain only when explicitly supplied. Do not create billable resources, publish a deliberately faulty release, send notifications, or destroy resources without user authorization for the applicable operation. Never request access keys in chat or commit them. Prefer AWS SSO or temporary credentials. Use an isolated project environment; never run failure tests against third-party or production endpoints. Work locally until cloud prerequisites and permissions are confirmed.

Read this file completely before implementation. Resolve implementation details against current AWS/provider documentation; pin compatible versions and record them. Where a choice is not specified, prefer the simplest solution that meets the rubric, record the decision, and avoid unnecessary dependencies. Treat the mandatory services and acceptance tests as hard requirements, not suggestions. Do not replace CodeDeploy with native ECS blue/green even if newer infrastructure supports it.

## 2. Assignment source and scope

Source: `ESE_UseCases.xlsx`, sheets `Use Cases` (UC13) and `Evaluation Criteria`, inspected directly. UC13 covers Units 3, 4, 5; CO3, CO4, CO5; difficulty Intermediate; indicative effort 18 hours. The case describes a faulty release that went unnoticed for hours. Required steps:

1. Containerize the application and publish to ECR.
2. ECS service with CodeDeploy blue/green and two target groups.
3. Attach CloudWatch 5xx/latency alarms to the deployment group.
4. Deploy a deliberately broken version.
5. Demonstrate automatic rollback and pipeline notification.

Required services: ECS, ECR, CodePipeline, CodeBuild, CodeDeploy, ALB, CloudWatch Alarms, SNS. Tools: Docker, Git. Deliverables: pipeline, AppSpec/task definition, rollback evidence (screenshots/video), README. The rubric additionally assesses IaC, security, networking, cost, architecture and viva. Terraform is our chosen IaC approach; CloudFormation is allowed by the rubric but not selected for this implementation.

### Scope boundaries

- Core application: Go HTTP reverse proxy, path routing, round-robin selection, local token-bucket rate limiting, structured logs, health/version endpoints.
- Three stateless mock backend APIs: users, products, orders. Use one small shared mock binary/image parameterized by service name; deploy as three ECS services. No database or real customer/payment data.
- Primary engineering outcome: metric-driven automatic rollback during CodeDeploy deployment monitoring, not arbitrary post-deployment remediation.
- No CDN, authoritative DNS, WAF, DDoS mitigation, real authentication service, global distributed rate limit, Kubernetes or multi-region deployment. Optional UI only after core evidence. CloudWatch dashboard is mandatory; custom React UI is not.

## 3. Architecture and decisions

Default region `ap-south-1`, environment `demo`, project prefix `sentinel-demo`; parameterize all. Use AWS Fargate Linux x86_64 for consistency with CodeBuild images. Two AZs, two public and two private subnets. Internet-facing ALB in public subnets; all workload ENIs in private subnets with no public IP. Gateway desired count 2, spread across AZs; each mock service desired count 1 for demo, explicitly not HA. Allow parameterized count 2 for each backend in HA mode. Gateway tasks share no session state. Gateway rolling task replacement is handled by ECS; deployment version changes are handled by CodeDeploy.

```mermaid
flowchart TD
    Client[Client / k6] --> ALB[Public ALB HTTPS listener]
    subgraph VPC[Two-AZ VPC]
      ALB --> A[Target group A]
      ALB --> B[Target group B]
      subgraph ECS[Private subnets / ECS Fargate]
        A --> Old[Original gateway task set]
        B --> New[Replacement gateway task set]
        Old --> SD[Cloud Map private DNS]
        New --> SD
        SD --> U[Users service]
        SD --> P[Products service]
        SD --> O[Orders service]
      end
    end
    Git[GitHub commit] --> CP[CodePipeline]
    CP --> CB[CodeBuild: test / scan / build]
    CB --> ECR[ECR immutable image]
    CB --> S3[S3 build artifact]
    S3 --> CD[CodeDeployToECS]
    ECR --> ECS
    CD --> ALB
    CD --> ECS
    ALB --> CW[CloudWatch metrics / alarms]
    ECS --> CW
    CW -. alarm .-> CD
    CW --> SNS[SNS email]
    CP --> EB[EventBridge pipeline failure rule]
    EB --> SNS
    CD --> SNS
```

A/B are persistent physical target groups; blue/green are deployment roles that can swap. A successful deployment promotes the replacement set. Do not assume target group A is permanently stable. The ALB balances gateway replicas and deployment traffic; the gateway routes by path and selects upstreams. No ALB path rules for backend routing. Use Cloud Map namespace `sentinel.local`, service DNS `users.sentinel.local`, `products.sentinel.local`, `orders.sentinel.local`. DNS resolution is dynamic: never hardcode task IPs; use bounded TTL / Go resolver behavior, and document DNS/connection reuse limitations. For multiple upstream URLs configure explicit round robin; DNS balancing across replicas is a separate mechanism and not guaranteed strict round robin.

Private egress: default to one NAT gateway in demo mode (explicit single-AZ egress trade-off). Offer per-AZ NAT in HA mode, or endpoint-only option for ECR API/DKR, S3 gateway, CloudWatch Logs, SSM/Secrets Manager as applicable. Compare costs before selecting endpoints; interface endpoints are billable per AZ. Default CodeBuild outside VPC with outbound internet for dependencies; ECS workloads do not need arbitrary inbound internet. Configure VPC DNS support/hostnames. Public subnets have IGW route; private route tables have selected egress route. Use ACM certificate for user-supplied domain and HTTPS listener 443; HTTP 80 redirects to HTTPS. ACM DNS validation requires domain control. If no domain available, permit explicitly documented HTTP-only temporary demo mode with restricted ingress; do not claim TLS criterion met. ALB-to-task HTTP is a documented trust boundary in demo; full internal TLS is not implemented. Optional end-to-end TLS only if requested.

## 4. Repository layout

```text
sentinel/
  AGENT_HANDOFF.md
  IMPLEMENTATION_STATUS.md
  README.md
  Makefile
  go.mod / go.sum
  cmd/gateway/main.go
  cmd/mock/main.go
  internal/config/
  internal/proxy/
  internal/ratelimit/
  internal/middleware/
  internal/mock/
  Dockerfile.gateway
  Dockerfile.mock
  compose.yaml
  .dockerignore
  .gitignore
  deploy/
    appspec.yaml
    taskdef.template.json
    buildspec.yml
  infra/
    bootstrap/                 # state bucket and ECR prerequisites
    modules/network/
    modules/security/
    modules/registry/
    modules/compute/
    modules/observability/
    modules/pipeline/
    environments/demo/
      main.tf
      variables.tf
      outputs.tf
      terraform.tfvars.example
      backend.hcl.example
  scripts/
    bootstrap-images.sh
    smoke.sh
    demo.sh
    collect-evidence.sh
    verify-cleanup.sh
  tests/load.js
  docs/architecture.md
  docs/runbook.md
  docs/security.md
  docs/cost.md
  docs/rubric.md
  docs/viva.md
  evidence/README.md
```

Use Go supported stable version verified at implementation time and pin builder image/version and base image digests. Pin Terraform CLI/provider ranges and commit `.terraform.lock.hcl`. No generated binaries, state, tfvars with secrets, `.env`, unredacted logs or credentials in Git.

## 5. Application contracts

### 5.1 Gateway HTTP interface

| Endpoint | Behavior |
|---|---|
| GET `/health` | 200 JSON `{"status":"ok"}` if HTTP process is ready; intentionally does not probe upstreams |
| GET `/version` | 200 JSON with immutable Git SHA and build version |
| GET `/users`, `/users/{id}` | Forward to users backend |
| GET `/products`, `/products/{id}` | Forward to products backend |
| GET `/orders`, `/orders/{id}` | Forward to orders backend |
| POST `/orders` | Optional stateless echo/mock creation; no real persistence |
| Unknown path | 404 JSON; never forward to arbitrary external hosts |
| Rate limited | 429 with Retry-After |
| Upstream connection failure | 502 JSON |
| Upstream timeout | 504 JSON |

Backend response: JSON with `service`, `path`, `method`, mock payload and optional instance hostname for demonstrating distribution. Preserve upstream status, query, request body and path. Gateway response headers `X-Sentinel-Version` and `X-Request-ID` on all responses, including errors; no internal address leakage. Set content type appropriately. Bound request bodies (e.g. 1 MiB) for demo endpoints. Reject unconfigured upstreams at startup except intentional valid-but-wrong fault profile. Route by exact prefix boundary: `/users` and `/users/...`, not `/usersXYZ`. Avoid user-controlled destination URL / open proxy / SSRF.

### 5.2 Configuration

`PORT=8080`, `APP_VERSION=<git-sha>`, `USERS_UPSTREAMS`, `PRODUCTS_UPSTREAMS`, `ORDERS_UPSTREAMS` (comma-separated validated HTTP URLs), `UPSTREAM_TIMEOUT=3s`, `RATE_LIMIT_RPS=100`, `RATE_LIMIT_BURST=200`, `LOG_LEVEL=info`. Compose uses service names; AWS uses Cloud Map DNS. Defaults for local dev only; deployment config explicit. Optional `/admin` endpoint requires token from SSM SecureString or Secrets Manager; prefer omitting admin endpoint if no feature needs it. To satisfy secrets rubric with genuine purpose, implement protected `GET /admin/status` returning only version/configured route names (no secret/upstream URLs), compare bearer token in constant time and log no authorization headers. Keep secret out of Terraform state: create secret metadata/parameter workflow, populate value through approved secure bootstrap, pass ARN via task definition `secrets`; execution role reads only that ARN. Do not pass plaintext through build artifacts or Docker args. If using SSM SecureString, document who creates/rotates value and required KMS permissions. In local mode use ignored `.env` or test fixture non-production token.

### 5.3 Proxy implementation

Use `net/http`, `httputil.ReverseProxy`, `slog` JSON and `sync/atomic` for per-route round robin. Prebuild proxies/transport; use `Rewrite` or equivalent with trusted forwarding semantics. Strip spoofed forwarding headers, set safe forwarding metadata; for client IP rate limiting behind ALB, only trust configured proxy hop and restrict gateway SG to ALB. If uncertain, use global per-task limiter rather than insecure client identity extraction. Configure transport dial/response-header/idle timeouts and context deadline; no automatic retry of non-idempotent requests. Graceful shutdown via SIGTERM and bounded `http.Server.Shutdown`; configure ECS stop timeout to allow draining. Set read-header timeout, idle timeout, suitable write timeout and max header bytes. Use a bounded rate-limiter map with TTL if per-client limits implemented, otherwise single per-task token bucket. Rate limit per task, not globally; document scaling multiplies aggregate quota. Exempt `/health` and `/version` from limiter; keep load below configured limiter.

Log fields: timestamp, level, request_id, method, route, status, duration_ms, version, error_category (when applicable). Never log tokens, bodies or raw sensitive query parameters. Ensure response recorder captures status correctly; preserve required writer interfaces for reverse proxy. Metrics for rollback come from ALB, not logs. Optional log insights per route/version.

### 5.4 Fault scenario design

Stable commit uses valid upstream ports. Create a separate demo-only faulty commit changing products and orders upstreams from port 8080 to port 9999 (or intentionally invalid private service endpoint). Do not expose runtime fault toggles to public users. Faulty configuration must be syntactically valid, gateway starts and `/health` returns 200, but real routes return 502. Keep change isolated and reversible. Use a release config file or build-time source change copied into the image/template; ensure Terraform does not overwrite it. Tests should remain meaningful: unit tests check normal routing and error handling, not falsify success for bad environment. A controlled fault fixture can have passing tests because it exercises valid configuration syntax but nonexistent deployment-specific upstream. Do not weaken normal CI tests to manufacture failure. Optional second latency fixture delays upstream response headers >1s while below gateway timeout. Never run both fault fixtures simultaneously for first demo.

## 6. Local development and tests

Implement Compose with gateway and three mock containers, private bridge network, only gateway port published on localhost. Use non-root multi-stage images, minimal runtime with CA roots, OCI labels and a healthcheck utility only if required. For ECS container health check choose a known executable available in image (e.g. gateway `healthcheck` subcommand or explicitly installed curl); never assume shell/curl in distroless. ALB independently probes `/health`.

Make targets: `test`, `lint`, `build`, `up`, `down`, `smoke`, `load`, `tf-validate`, `plan`, `deploy` (explicit approval), `evidence`, `destroy` (explicit approval). Local acceptance:

- `go test ./...`, `go test -race ./...`, `go vet ./...` pass; format check clean.
- `httptest` covers route boundaries, path/query/body preservation, unknown routes, 502/504, upstream status passthrough, headers, round robin, parallel access, limiter, admin unauthorized/authorized and shutdown behavior.
- Compose smoke validates all routes, version, health and expected backend identity; unknown route returns 404; invalid token returns 401/403. Test rate limiter separately from rollback load.
- Stable and faulty images have distinct immutable tags and version headers. Faulty image passes health, returns expected 502 on selected routes. All tests and known limitations documented.

## 7. Terraform implementation

### 7.1 Bootstrap and state

Avoid chicken-and-egg dependencies: bootstrap state and ECR first, build/push initial stable gateway and mock images, then provision runtime/pipeline referencing existing immutable image tags/digests. Bootstrap stack uses local state initially; secure it; optionally migrate to dedicated S3 backend with versioning, public-access block, encryption, TLS-only bucket policy and S3 lockfile (`use_lockfile = true` if compatible with chosen Terraform version). Separate state keys per stack/environment. Do not put backend bucket in stack it manages; destroy state storage last only when explicitly approved and after state backup. Provide repeatable scripts and docs for GitHub connection authorization, SNS email confirmation and ACM DNS validation; these external consent steps are not avoidable via Terraform alone. Document them rather than pretending fully unattended.

### 7.2 Modules and inputs

Network: VPC, 2 AZs, 2 public/private subnets, IGW, selected NAT/endpoint setup, route tables, DNS. Security: distinct ALB/gateway/backend SGs; ALB ingress 443 (80 redirect) from approved CIDRs, gateway ingress 8080 only from ALB SG, backend ingress 8080 only from gateway SG (self only if justified), egress narrowly scoped where practical (DNS, backend, AWS HTTPS); avoid 0.0.0.0/0 inbound on workloads. Registry: gateway/mock repos immutable tags, scan on push, encryption, lifecycle retaining recent releases and stable rollback images; no `latest`. Compute: cluster, Cloud Map namespace/services, task definitions, ECS services, ALB and two IP target groups (HTTP 8080, VPC), listeners, deployment controller. Observability: logs with retention 7/14 days, CloudWatch alarms/dashboard, SNS, EventBridge rule. Pipeline: CodeConnections, artifact bucket, CodeBuild project, CodePipeline, CodeDeploy ECS application/group, service roles. Keep module interfaces explicit.

Required parameters: region, prefix, environment, VPC CIDR, AZs, CIDRs, egress mode, task CPU/memory/count, gateway/mock initial image, repo owner/name/branch, connection ARN or creation flag, notification email, certificate ARN/domain, ingress CIDRs, alarm thresholds, log retention, cost tags, optional autoscaling. Default task sizes 256 CPU units/512 MiB, subject to measurement. `Project`, `Environment`, `Owner`, `ManagedBy` tags. Outputs: ALB URL/DNS, ECR URIs, cluster/service, pipeline name, deployment group/application, target group names, dashboard and alarm names, SNS topic ARN. Never output secret values.

### 7.3 ECS and ALB details

One gateway ECS service with `deployment_controller { type = "CODE_DEPLOY" }`; desired 2; initial stable task definition and original target group. Separate backend services use normal ECS rolling controller and service discovery, not CodeDeploy. Gateway and mock task definitions use `awsvpc`, FARGATE, Linux/X86_64, container port 8080, awslogs, non-root UID, no privileged mode; read-only filesystem where compatible. Task execution role for pull/log/secret injection; separate task role only if application calls AWS APIs (otherwise no permissions). Fargate private networking, `assign_public_ip=false`. ALB target type `ip`, health path `/health`, matcher 200, interval 15s, timeout 5s, healthy/unhealthy thresholds 2, deregistration delay around 30s for demo. ALB listener production 443 (or demo 80); optional test listener restricted to approved CIDR, not necessary for minimum demo. No sticky sessions for canary load.

CodeDeploy owns gateway task-definition revision and production listener weights/default action after bootstrap. Terraform must ignore narrowly scoped changes to ECS service task definition and load balancer attachment plus CodeDeploy-managed listener/rule default action, according to actual provider behavior. Do not use blanket `ignore_changes=all`. Validate post-deployment `terraform plan` does not revert traffic or stable version. If autoscaling enabled, separate ownership of desired count; avoid scaling during rollback demo because it may interfere with deployment stabilization. Provide optional target-tracking policy and document scale-out behavior/limitations. Do not use ECS circuit breaker for CodeDeploy-controlled gateway; native controller features are not equivalent. Backend rolling services may use ECS deployment circuit breaker.

### 7.4 IAM / security

Use separate roles for pipeline, build, deploy, task execution, task runtime and optional EventBridge targets. Scope permissions to project resources and constrained `iam:PassRole` to exact task roles where possible. CodeDeploy ECS service role can use AWS managed baseline if necessary, document scope and reason; tighten where supported. CodeBuild needs ECR auth (`GetAuthorizationToken` requires `*`), push to named repos, artifacts S3, logs, optional KMS. CodePipeline needs connection use, artifacts, CodeBuild start/read, CodeDeploy actions, ECS task registration and pass role. No broad AdministratorAccess on runtime/build roles. KMS encryption for S3 artifacts and state, ECR encryption (KMS where appropriate), log encryption where configured, secret encryption; document key policies and service principals. TLS-only S3 access, block public access. Scan dependencies (govulncheck) and built image (Trivy, fail on HIGH/CRITICAL fixable vulnerabilities or explicitly documented time-limited exceptions). ECR scan-on-push supplements synchronous build gate; do not claim asynchronous scan blocks pipeline unless verified. Pin scanner version/checksum and record vulnerability results. Never log secrets.

## 8. CI/CD implementation

Use GitHub via AWS CodeConnections source action, branch `main` or dedicated isolated `demo` branch. Connection must be authorized by owner; pipeline should not silently deploy to unrelated environments. CodePipeline stages Source → Build → Deploy. Build input SourceArtifact, output BuildArtifact. Use pipeline execution mode QUEUED or equivalent serialization; prevent simultaneous demo deployments. CodeBuild standard Linux x86_64 image with Docker privileged mode only on isolated build project (not runtime); no VPC unless needed. Pin project runtime versions. Build steps:

1. Resolve commit SHA from `CODEBUILD_RESOLVED_SOURCE_VERSION`; validate format; obtain ECR login via AWS CLI.
2. Run format check, vet, tests, race tests where feasible, govulncheck.
3. Build gateway image with immutable version and commit labels, run Trivy policy, push only after passing gates. For retry of identical SHA, reuse verified existing immutable image only if its provenance matches; otherwise fail clearly.
4. Resolve pushed image digest via ECR API. Emit `imageDetail.json` containing the immutable image URI (prefer digest; confirm action accepts selected URI). Render task definition template with actual region, execution role ARN, Cloud Map DNS, log group, secret ARN and version, preserving `<IMAGE1_NAME>` literally for deploy action. Validate JSON/YAML. Use source-controlled templates, not console-generated artifacts.
5. Export `imageDetail.json`, `taskdef.json`, `appspec.yaml`, test/scan summary in BuildArtifact. Use S3 encrypted artifacts. Keep image URI and SHA visible in logs, no secrets.
6. Deploy action provider `CodeDeployToECS`, configuration `ApplicationName`, `DeploymentGroupName`, `TaskDefinitionTemplateArtifact=BuildArtifact`, `TaskDefinitionTemplatePath=taskdef.json`, `AppSpecTemplateArtifact=BuildArtifact`, `AppSpecTemplatePath=appspec.yaml`, `Image1ArtifactName=BuildArtifact`, `Image1ContainerName=IMAGE1_NAME` (placeholder identifier, not the ECS container name). The actual container name in AppSpec and task definition is `gateway`. Confirm provider field spellings against official action reference.

Template task definition (illustrative; render non-image placeholders in build):

```json
{
  "family": "sentinel-demo-gateway",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "256",
  "memory": "512",
  "runtimePlatform": {"operatingSystemFamily":"LINUX","cpuArchitecture":"X86_64"},
  "executionRoleArn": "${EXECUTION_ROLE_ARN}",
  "containerDefinitions": [{
    "name": "gateway",
    "image": "<IMAGE1_NAME>",
    "essential": true,
    "user": "10001",
    "portMappings": [{"containerPort":8080,"protocol":"tcp"}],
    "environment": [{"name":"APP_VERSION","value":"${COMMIT_SHA}"}],
    "secrets": [{"name":"ADMIN_TOKEN","valueFrom":"${ADMIN_SECRET_ARN}"}],
    "logConfiguration": {"logDriver":"awslogs","options":{
      "awslogs-group":"${LOG_GROUP}","awslogs-region":"${AWS_REGION}","awslogs-stream-prefix":"ecs"
    }}
  }]
}
```

Add explicit upstream config, timeouts, limiter, healthcheck and stop timeout in final template. Bootstrap definition and pipeline template must match except version/image and intentional release-specific config; use common generation logic or compare via tests.

```yaml
version: 0.0
Resources:
  - TargetService:
      Type: AWS::ECS::Service
      Properties:
        TaskDefinition: <TASK_DEFINITION>
        LoadBalancerInfo:
          ContainerName: gateway
          ContainerPort: 8080
```

```json
{"ImageURI":"ACCOUNT.dkr.ecr.REGION.amazonaws.com/sentinel-demo-gateway@sha256:DIGEST"}
```

Do not use `imagedefinitions.json` (standard ECS deploy contract). Mock image bootstrap is scripted; mock releases need not participate in gateway pipeline. Document that scope explicitly.

## 9. CodeDeploy and CloudWatch rollback

Create ECS compute platform application and deployment group targeting gateway service and ALB production listener with both target group names. Set deployment style BLUE_GREEN / WITH_TRAFFIC_CONTROL, config `CodeDeployDefault.ECSCanary10Percent5Minutes` (use 15-minute variant if validation shows 5 minutes too short), original task termination wait e.g. 5 minutes, ready action auto continue when configured. Configure rollback enabled for `DEPLOYMENT_FAILURE` and `DEPLOYMENT_STOP_ON_ALARM`; attach alarms and set ignore poll alarm failure false. Verify actual CodeDeploy behavior and provider configuration, not merely intended values. Do not manually shift listener traffic to simulate a successful rollback. Record deployment ID, rollback deployment ID if provided, error information and primary task definition after recovery.

### Alarm strategy

Use ALB namespace `AWS/ApplicationELB`. For predictable detection regardless of role swaps, create 2 per-target-group error alarms and 2 per-target-group p95 latency alarms, attach all to deployment group. Physical A and B dimensions use target group ARN suffix and load balancer ARN suffix. Error numerator `HTTPCode_Target_5XX_Count` Sum; denominator `RequestCount` Sum with matching dimensions. Metric math use explicit zero/missing handling, e.g. `IF(req>0,100*FILL(err,0)/req,0)`; validate CloudWatch accepts expression and both alarm dimensions actually produce metrics. Default error threshold >5%, period 60s, 2 of 2 datapoints; latency `TargetResponseTime` extended statistic p95 >1 second, 60s, 2 of 2; treat missing data notBreaching (idle target group should not stop rollout), document blind spot and require active load. Set evaluate-low-sample-count percentile behavior explicitly based on test load. Test real metric math via dashboard and CloudWatch APIs. If metric math is unreliable, use per-target-group 5xx count alarm with justified fixed load and threshold, still graph error rate; disclose choice. Do not rely only on `HTTPCode_ELB_5XX_Count` because gateway-generated 502 is target 5xx. Include ALB-wide error rate/latency and both target groups in dashboard. Include ECS CPU/memory, healthy host count and request count. Attach alarms to CodeDeploy, not just SNS.

For equal route mix, two broken routes produce ~67% candidate error rate, ~6.7% overall at 10% canary (assuming stable zero errors). Per-group alarms avoid dilution and remain valid after successful deployments swap target groups. Metrics are sampled and published with delay; two periods is not a guaranteed two-minute recovery. Start continuous load before commit; allow enough time for provisioning, alarm evaluation and rollback. Use a sufficiently long canary window to prevent full rollout before alarm detection. The alarm must trigger from real application requests, not `set-alarm-state`. CloudWatch alarms monitor only during CodeDeploy's active deployment/monitoring window; no indefinite automated rollback claim. Post-release incidents outside window are alerts/runbook, optional future work.

### Notifications

Create SNS topic and confirmed email subscription. Configure CloudWatch alarm actions for ALARM (optional OK recovery). Add CodeDeploy deployment event triggers for failure, success, rollback where supported, and EventBridge rule for CodePipeline state change `FAILED` filtered to pipeline name targeting SNS (topic policy grants EventBridge publish). Confirm SNS topic encryption/key policy permits relevant AWS services if using KMS. Native emails may be raw event JSON; don't fabricate formatted email. Confirm actual receipt and redact address/account IDs in evidence. Pipeline failing while service recovers is expected, not a test failure.

## 10. Demo and evidence protocol

Run this in dedicated demo environment only after user approval. Use `k6` constant-arrival-rate scenario, e.g. 10 iterations/s * 3 route GETs = 30 req/s, for adjustable duration covering entire deploy. Preallocate VUs, monitor dropped iterations; no arbitrary traffic floods. Record time, HTTP status, version and route with sampled logs; use `X-Sentinel-Version` to prove traffic shifting. Keep k6 failure threshold disabled or informational only for intentional faulty release so it continues through recovery; stable smoke must enforce success. Use GET only, no external systems. Collect actual data and do not generate fake screenshots.

1. Preflight: AWS identity, region, billing estimate, quotas, GitHub connection AVAILABLE, SNS confirmed, certificate validated if TLS, images present, ECS services stable, baseline alarms OK (unused target groups may be insufficient data until configured), ALB health good. Save baseline configuration and Terraform plan.
2. Stable baseline: call all routes and `/version`; verify response bodies identify correct service; start k6, measure baseline, save ALB and ECS screenshots.
3. Successful deployment: commit benign visible change/version. Push via approved demo branch. Capture pipeline stage success, ECR digest, new task set, canary traffic shift and final version. Verify actual CodeDeploy status Succeeded and 100% current version. Wait for cleanup of prior set. This also proves physical target groups can swap roles.
4. Failure: push isolated wrong-port fixture commit, under continuous load. Capture pipeline execution and deployment IDs; show candidate tasks healthy and `/health` success while products/orders return 502; version header identifies candidate. Capture A/B target group and weighted listener before rollback if possible.
5. Alarm: capture ALARM state/history, error graph, relevant log events, CodeDeploy failure reason. No manual rollback, no alarm state injection. Observe rollback and stable task set restoration. Collect SNS alarm/pipeline failure email. If not triggered, diagnose metric dimensions, insufficient traffic, limiter, window, or role permissions; repeat only after environment stable and approval.
6. Recovery: validate all routes return 200, stable commit SHA matches last known successful release (not necessarily initial v1), alarm clears after normal evaluation, failed candidate no longer serves traffic. Record recovery timestamps and actual impacted requests; distinguish sampled counts vs exact counts. Revert fault commit / restore clean source branch before subsequent deploy. No deletion of ECR stable images while required.
7. Document: include actual timestamps UTC and local, IDs redacted as needed, logs, screenshots, short screen recording, costs, test results, architecture diagram, limitations and team contribution. Do not claim failure-free deployment or zero downtime if failed requests observed.
8. After final evaluation, approved teardown: stop load, disable pipeline triggers, wait for active deployment to finish, remove service/ALB/target groups and networking via Terraform dependency graph, remove Cloud Map, IAM roles, SNS, logs, ECR images/repos, artifact bucket versions, endpoints/NAT/EIPs, optional KMS keys (schedule deletion, disclose pending state), CodeConnections if dedicated, budget if dedicated, and state bootstrap last. Never destroy shared/account-wide resources. Check region-specific residual billable resources and save cleanup evidence. Billing may lag.

### Evidence checklist

| File or evidence | Required contents |
|---|---|
| `evidence/01-architecture.*` | Actual AZ/subnet/network and request/deploy diagrams |
| `evidence/02-terraform.*` | validate, plan/apply outputs, state backend approach, tags |
| `evidence/03-pipeline.*` | commit-triggered success, tests/scanner, ECR digest |
| `evidence/04-blue-green.*` | ECS task sets and both target groups, weighted listener |
| `evidence/05-fault.*` | candidate healthy yet actual route 502, version header |
| `evidence/06-alarm.*` | 5xx and latency dashboard, alarm history |
| `evidence/07-rollback.*` | CodeDeploy automatic rollback cause/status, stable route smoke |
| `evidence/08-notifications.*` | confirmed SNS email for alarm and pipeline failure |
| `evidence/09-security.*` | IAM/SG summaries, TLS, scan results (redacted) |
| `evidence/10-cost.*` | actual AWS Pricing Calculator estimate and assumptions |
| `evidence/11-cleanup.*` | destroy output and residual-resource checks after demo |
| `evidence/demo.mp4` or link | working release, failure, automated recovery (optional alongside screenshots) |

Write collection script using read-only AWS CLI `ecs describe-services`, `describe-task-sets`, `elbv2 describe-target-health`, `describe-listeners`, `deploy get-deployment`, `cloudwatch describe-alarms`, `describe-alarm-history`, `codepipeline get-pipeline-execution`, `ecr describe-images` and relevant log queries. Verify commands and output formats. Redact tokens, signed URLs and sensitive identities before publication. Record actual source output for each assertion.

## 11. Implementation sequence and definition of done

| Phase | Work | Exit gate |
|---|---|---|
| 0 | Inspect repo, tool versions, credentials/preconditions, project decisions | Status file + config contract, no cloud mutations |
| 1 | Gateway, mock services, tests | Go tests/race/vet, routing/fault fixtures |
| 2 | Docker/Compose/k6 | Local stable/fault smoke, non-root containers |
| 3 | Terraform modules and bootstrap | fmt/validate, plan review, cost estimate; explicit authorization before apply |
| 4 | Initial cloud images and ECS/ALB | Healthy gateway/backend services, HTTPS or disclosed exception, baseline requests |
| 5 | Pipeline and security | Successful commit-triggered deployment, scanner logs, no drift |
| 6 | Alarms/SNS and rollback | Actual alarm-driven recovery, pipeline notification and stable SHA |
| 7 | Documentation and viva | README, runbook, rubric evidence map, contribution history |
| 8 | Cleanup | After final demo and approval, verified resource teardown |

Do not skip phase gates. If blocked by domain, permission, AWS availability or funds, complete local artifacts, leave infrastructure plan and exact next commands, and label missing evidence honestly. No artificial demo evidence. The 18-hour assignment estimate is guidance, not a promise; cloud authorization and evaluation timing are outside agent control.

## 12. Rubric traceability (70 marks)

| Criterion | Max | Implementation / evidence required for excellent target |
|---|---:|---|
| Problem Understanding & Architecture Design | 8 | Clear problem, two-AZ subnet and data-flow diagrams, justified HA/scaling, Well-Architected mapping |
| Correct Implementation of AWS Services | 12 | All eight mandatory services integrated and working, correct VPC/SG/subnets, real rollback |
| Infrastructure as Code & Automation | 10 | Modular parameterized Terraform, state management, environment parity, repeatable create/destroy |
| CI/CD Pipeline & Deployment Strategy | 10 | Commit-driven build/test/deploy, immutable artifacts, blue-green/canary and demonstrated rollback |
| Security & DevSecOps Practices | 8 | Scoped IAM, secret injection, KMS/TLS, scan gates, restricted SGs |
| Monitoring, Logging & Reliability | 7 | Logs/metrics, dashboard, alarm notification, failure recovery, health checks/task replacement |
| Cost Awareness & Resource Hygiene | 3 | AWS Pricing Calculator, right-sizing, tags, cleanup evidence |
| Documentation & Version Control | 5 | README/setup, diagrams, meaningful commits/branches, readable code |
| Demonstration & Viva | 7 | Live successful and failed deployment, trade-offs, SAA-C03 concepts, individual contribution |
| Total | 70 | Marks are evaluator decisions, not guaranteed by this specification |

Explicit rubric penalties: console-only without IaC caps criterion 3 at Needs Improvement (0–4); hard-coded AWS access keys cap criterion 5 at 2; all AWS resources must be deleted after final demo with evidence; viva may be individually graded. Rubric permits teams of 1–3. Record which items are implemented and link actual evidence, not checkmarks alone.

### Well-Architected mapping

Operational excellence: Git-driven CI/CD, IaC, alarms/runbook, versioning. Security: least privilege, private subnets, secret injection, TLS/encryption, scanning. Reliability: multi-AZ gateway, health checks/task replacement, blue-green rollback, bounded upstream timeouts. Performance efficiency: stateless Go proxy, pooled connections, right-sized Fargate, p95 alarms, optional autoscaling. Cost optimization: short-lived demo, small tasks, NAT/endpoint cost comparison, budgets/tagging, cleanup. Sustainability: right-size and remove unused workloads; avoid claiming quantified environmental impact without data.

## 13. Cost and operational constraints

Build an actual AWS Pricing Calculator estimate for chosen region; include 2 gateway tasks + 3 mock tasks baseline, extra 2 gateway tasks during deployment, Fargate vCPU/memory, ALB hours/LCUs, NAT or endpoints and data processing, public IPv4 where applicable, ECR storage/scans, CodeBuild minutes, CodePipeline type/executions, S3, logs/metrics/alarms/dashboard, KMS, SNS and domain if needed. State assumed hours, request volume, log ingestion, retention, free-tier eligibility (never assume free). Compare demo-only vs HA topology and note single NAT and single backend tasks trade-off. Create optional project budget alert if authorized; budget alerts are not a hard spending cap. Minimize deployment windows and remove resources promptly after final demo. Actual prices must be verified at provisioning time; this document does not quote live pricing.

## 14. Documentation and viva requirements

README should cover problem, features, scope, local quickstart, prerequisites, architecture, Terraform bootstrap and destroy, CI/CD flow, secret handling, environment variables, demo steps, links to evidence, limitations, cost and troubleshooting. `docs/runbook.md` should explain ALARM → CodeDeploy status → rollback verification → source revert, plus manual recovery outside deployment window (requires approval). `docs/rubric.md` maps each criterion to actual files/evidence. Maintain meaningful feature commits and PRs where applicable. Record each member's actual contributions; do not invent contributor history.

Viva questions to prepare: Why ECS vs ECR vs Fargate? Why ALB plus custom gateway? What are task vs task definition vs service vs task set? Why two target groups and how roles swap? Why health check still passes? What distinguishes target vs ELB 5xx? How are percentile and rate alarms calculated? What if there is no traffic? Why canary over all-at-once? Who performs rollback and when? Why is pipeline failed even if app recovered? What does Terraform own versus CodeDeploy? How are private tasks able to pull ECR and emit logs? Why execution role differs from task role? How do IAM, KMS, TLS and secret injection work? What are NAT costs and HA trade-offs? Why per-task rate limiting is not distributed? How would you detect failures after the deployment window? How do you prove recovery and teardown?

## 15. Cloud prerequisites and open decisions

Agent must obtain or confirm before AWS apply: intended AWS account/profile and authorized budget; region; GitHub owner/repo/branch and authorized connection; notification email with confirmation; domain/certificate availability or temporary HTTP exception; chosen egress mode and cost; team member names only if needed for contribution records. Select exact versions and validate IAM permissions, service quotas and current AWS provider schemas. No credentials or domain were provided in this conversation. No cloud stack was deployed as part of this handoff. The original assignment requires real evidence; infrastructure and demo must still be executed.

## 16. Official technical references

- ECS CodeDeploy deployment controller: https://docs.aws.amazon.com/AmazonECS/latest/developerguide/deployment-type-bluegreen.html
- CodePipeline CodeDeployToECS action and artifact configuration: https://docs.aws.amazon.com/codepipeline/latest/userguide/action-reference-ECSbluegreen.html
- ECS deployment lifecycle: https://docs.aws.amazon.com/codedeploy/latest/userguide/deployment-steps-ecs.html
- Image artifact file reference: https://docs.aws.amazon.com/codepipeline/latest/userguide/file-reference.html
- ECR private connectivity: https://docs.aws.amazon.com/AmazonECR/latest/userguide/vpc-endpoints.html
- Fargate networking: https://docs.aws.amazon.com/AmazonECS/latest/developerguide/fargate-task-networking.html
- AWS Pricing Calculator: https://calculator.aws/
- AWS Well-Architected: https://aws.amazon.com/architecture/well-architected/

Assignment requirements are from the workbook. Application architecture, exact thresholds, file structure, tooling, sizing and implementation choices are proposed engineering decisions; verify against actual behavior before submission.

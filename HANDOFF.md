# Sentinel handoff for the next agent

This is the **current implementation handoff**, written after the AWS rollback test. Read [EXAM_GUIDE.md](EXAM_GUIDE.md) for the explanation and exam demo, [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) for measured results, and [AGENT_HANDOFF.md](AGENT_HANDOFF.md) for the original assignment specification. The original handoff's opening status says the project was not implemented; that statement is historical and is superseded by the live evidence here. Treat the user's current request and approvals as authoritative. Do not infer permission for new cloud spending, a repeated fault test, TLS changes or teardown from this file alone.

## Repository and deployed environment

| Item | Current known value |
|---|---|
| GitHub | Private [ayushi-work/sentinel-uc13](https://github.com/ayushi-work/sentinel-uc13), deployment branch `demo` |
| Local checkout in this workspace | `outputs/sentinel` |
| Packaged copy | `outputs/Sentinel.zip`; regenerate after any committed edits with `git archive` so ignored state and secrets stay out |
| AWS | Authorized account ending `9701`, CLI profile `default`, region `ap-south-1` |
| Names | Cluster, pipeline, CodeDeploy application and group `sentinel-demo`; ECS gateway service `gateway`; mock services `users`, `products`, `orders` |
| Live API | `http://sentinel-demo-1666732090.ap-south-1.elb.amazonaws.com`, restricted to the previously approved public client IP |
| GitHub connection | `sentinel-demo-github` is AVAILABLE and the AWS Connector installation is scoped to only `ayushi-work/sentinel-uc13` |
| Last verified pushed source before this handoff edit | `132de3e907ad80dbc058c9cb211873a0b216b8f3` |
| Last verified pipeline/deployment | Pipeline `ae72c5f1-e4cf-4d8b-b7fd-e02101264e42` and CodeDeploy `d-UP3NLB67M`, both SUCCEEDED |
| Last verified ECS state | Gateway task definition revision 5 is the sole PRIMARY task set, STEADY_STATE, two running tasks. All four project alarms are OK. |

**Read this state dynamically.** Pushing this handoff and exam guide to `demo` will itself start another pipeline and produce a new SHA, image, task definition and deployment. Do not use the table above as proof of what is current after that push. Run the read-only checks below. The live endpoint may time out if the next agent's public IP differs from the approved CIDR. Do not broaden ingress as a troubleshooting shortcut.

## What was proved

1. A commit-triggered healthy build and deployment worked. The first successful pipeline was `e5f5e37b-2eaa-461b-8340-396b0aa9a05e`, CodeDeploy `d-4XUUCB47M`. Listener weights moved 100/0 → 90/10 → 0/100. A 30 minute k6 run sent 54,003 requests with no HTTP failures or dropped iterations.
2. The isolated faulty release at SHA `de18e4955a61506adaa93d12a27836aefa95f6ea` passed CodeBuild without disabling tests or scanners. It changed products and orders to refused loopback port 9999 while `/health` and users kept working. Pipeline `91871f9a-0979-4647-99c6-a3e62b97d2d3` reached CodeDeploy `d-IJ1QIU47M`. The 10% canary produced real 502 responses.
3. `sentinel-demo-a-error-rate` observed two 60-second periods at about 60.98% and 67.93%, above its 5% threshold. It moved OK → ALARM at 17:27:35 UTC on 13 December 2026. CodeDeploy stopped the faulty deployment with `ALARM_ACTIVE` and created automatic rollback `d-6JMPSV47M`, which SUCCEEDED. The original task set and 100% listener route were restored. The pipeline FAILED, which is the correct outcome for that faulty release. No manual alarm state or listener shift was used.
4. The designated mailbox received CloudWatch ALARM, CodePipeline FAILED and CodeDeploy rollback SUCCEEDED notices. The alarm returned to OK at 17:37:35 UTC. During the 35 minute fault test k6 sent 63,000 requests and recorded 569 expected failures. After rollback drain, the detailed observer recorded 396 consecutive 200 responses on the restored SHA.
5. A clean source commit `77781356c6d5acaf19af5881ff6731808c97d93e` succeeded in pipeline `5c86b67d-a731-430b-a9fc-4d573de06036`, deployment `d-SEJH5M47M`. Its route observer saw 1,388/1,388 HTTP 200 across the canary and full shift. A documentation release at SHA `132de3e907ad80dbc058c9cb211873a0b216b8f3` then succeeded in pipeline `ae72c5f1-e4cf-4d8b-b7fd-e02101264e42`, deployment `d-UP3NLB67M`; its observer saw 3,600/3,600 HTTP 200. A separate 25 minute k6 run sent 45,003 requests with zero failures and zero dropped iterations.
6. Real Terraform plans after the stable release, rollback, clean release and final documented release reported **no changes**. The most recent live `scripts/smoke.sh` returned `Smoke passed, fault=false`, and `/version` returned the last documented SHA above.

The shareable evidence is in `evidence/local/`. Start with [fault pipeline](evidence/local/fault-pipeline.jpg), [alarm history](evidence/local/alarm-history.jpg), [automatic rollback](evidence/local/automatic-rollback.jpg), [fault rollout summary](evidence/local/fault-rollout-summary.json), [fault metric sample](evidence/local/fault-metric-sample.json), [notifications](evidence/local/rollback-notifications.json), [clean rollout](evidence/local/clean-rollout-summary.json), [final documented rollout](evidence/local/documented-clean-rollout-summary.json), and [clean smoke](evidence/local/clean-release-smoke.json). Private exact AWS responses, logs, Terraform plans, original screenshots and load output are under ignored `evidence/raw/` in the local workspace only. Do not commit or archive that directory.

## First checks on takeover

From the repository root, confirm identity and the source branch before making changes:

```bash
export AWS_PROFILE=default AWS_REGION=ap-south-1
aws sts get-caller-identity
git status --short
git rev-parse HEAD
git ls-remote origin refs/heads/demo
aws codepipeline list-pipeline-executions --pipeline-name sentinel-demo --max-items 5 --query 'pipelineExecutionSummaries[].{id:pipelineExecutionId,status:status}'
aws ecs describe-services --cluster sentinel-demo --services gateway --query 'services[0].taskSets[].{status:status,taskDefinition:taskDefinition,running:runningCount,steady:stabilityStatus}'
aws cloudwatch describe-alarms --alarm-names sentinel-demo-a-error-rate sentinel-demo-b-error-rate sentinel-demo-a-p95 sentinel-demo-b-p95 --query 'MetricAlarms[].{name:AlarmName,state:StateValue}'
BASE_URL=http://sentinel-demo-1666732090.ap-south-1.elb.amazonaws.com bash scripts/smoke.sh
terraform -chdir=infra/environments/demo plan -detailed-exitcode -input=false
```

The identity command exposes the full account ID and principal locally; avoid posting its output. The smoke command works only from the allowed client IP. A Terraform detailed exit code of 0 is no drift, 2 means a proposed change, and 1 means an error. Read the plan before any apply. The gateway uses `CODE_DEPLOY`, so inspect `taskSets` and target health, not an ECS rolling deployment waiter. The physical A/B groups swap roles after releases; do not assume A is always old or B is always new.

## Code and infrastructure map

- `cmd/gateway`, `internal/config`, `internal/proxy`, `internal/ratelimit`, `internal/middleware`, `internal/server` implement the Go proxy. `cmd/mock`, `internal/mock` implement the stateless backends. `tests/` covers routing, limits, concurrency, errors and artifact rendering.
- `deploy/release.json` is currently the **stable** profile. `tests/fixtures/fault-release.json` is the intentional cloud fault; `tests/fixtures/stable-release.json` is the stable reference. Do not leave the fault in the deployment branch.
- `deploy/buildspec.yml`, `scripts/ci-build.sh`, `scripts/render-taskdef.py`, `deploy/taskdef.template.json` and `deploy/appspec.yaml` implement the build and CodeDeploy artifact contract. The gateway image tag is the Git SHA and deployment uses its digest. Trivy and govulncheck are pinned; do not weaken their exit gates.
- `infra/bootstrap/` creates KMS, versioned encrypted state storage, ECR repositories and secret metadata. `infra/environments/demo/` configures the deployed runtime; `infra/modules/` contains network, security, compute, observability and pipeline. Real local tfvars/backend files and state are ignored and sensitive. Runtime Terraform state is in the configured encrypted S3 backend with lockfiles; bootstrap state is local and protected. Do not delete or migrate either without a reviewed plan.
- `scripts/collect-evidence.sh`, `scripts/smoke.sh`, `tests/load.js` and `docs/runbook.md` describe repeatable checks. `scripts/demo.sh` only prints instructions; it does not deploy anything.
- `IMPLEMENTATION_STATUS.md` and `evidence/README.md` record what was actually verified. `EXAM_GUIDE.md` is the student-facing walkthrough. `AGENT_HANDOFF.md` is the initial specification, not a current status report.

## Authorization, cost and unfinished work

The user approved this account, use of existing free credits where possible, the private GitHub repository, notifications to the configured address, and temporary HTTP restricted to the approved public IP. The user authorized the controlled faulty release for the completed rollback test. A new fault run is a new operational decision: check the user's current request, environment and remaining credits before repeating it. The user has **not** approved teardown before evaluation. The stack remains running and consumes credits; AWS credits are not a hard spending limit. Do not quote the earlier balance as current, because billing data lags and other account usage may change it.

Remaining substantive items:

1. Prepare a complete AWS Pricing Calculator share/export with all managed service charges. [Cost worksheet](docs/cost.md) contains a verified partial core scenario and rates, **not** a full bill.
2. If the user supplies a domain and valid Mumbai ACM certificate, implement and test HTTPS in a reviewed change. The current external endpoint is restricted HTTP. Do not claim the TLS criterion has been met.
3. After the user's evaluation and explicit teardown authorization, review a destroy plan and remove dedicated runtime resources, then bootstrap resources last after state backup and inventory. Verify residual S3 versions, ECR images, NAT/EIP, logs, secrets and KMS scheduling, plus later billing. Do not destroy the live demo now.
4. Optional improvements include two NAT gateways, two backend tasks per service and gateway autoscaling. These are documented availability trade-offs, not blockers to the verified rollback demonstration. Discuss cost before changing them.

The exact Go toolchain is 1.26.12, Terraform 1.16.1 and AWS provider 6.75.0. The demo uses one NAT and one task per mock service, two gateway tasks, and four target group alarms. A repository scoped AWS Connector installation fixed earlier `No Branch`/`No Commit` source failures. The application secret is in Secrets Manager; its value must never go to chat, Git, logs or Terraform state. Raw SNS emails can include account identifiers and unsubscribe URLs and should remain private.

## Publishing and packaging changes

The user's workflow expects changes pushed to GitHub. A push to `demo` triggers another pipeline, even for documentation only. Monitor that execution to CodeBuild and CodeDeploy SUCCEEDED, then check the PRIMARY task set, alarms, smoke and Terraform drift before declaring completion. Keep README and status aligned with actual results; never present a local manual restoration as automatic AWS rollback.

Package only tracked files, after the commit, from the repository root:

```bash
git archive --format=zip --prefix=sentinel/ -o ../Sentinel.zip HEAD
unzip -t ../Sentinel.zip
```

This excludes ignored `evidence/raw/`, `.env`, tfvars, backend files, state, plans, scanner caches and credentials. The ZIP is local unless the user separately requests a GitHub Release upload. Do not put it into the source repository just to make it downloadable.

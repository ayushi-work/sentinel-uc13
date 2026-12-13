# Sentinel exam explanation and demo

This guide describes the **verified** UC13 implementation: an ECS blue/green deployment controlled by CodeDeploy, with CloudWatch alarm based automatic rollback. The [README](README.md) explains setup, [architecture](docs/architecture.md) shows the topology, [rubric map](docs/rubric.md) maps evidence to criteria, and [viva notes](docs/viva.md) provide short answers. The [implementation status](IMPLEMENTATION_STATUS.md) records actual test results. The live demo is in the authorized Mumbai AWS account and is still running, so check its state and costs before the exam.

## One minute introduction to say aloud

> A deployment can pass container health checks yet break real customer routes. Sentinel is a small Go API gateway that makes this failure visible. GitHub pushes start a CodePipeline build, which tests and scans an immutable image, then CodeDeploy creates a replacement ECS task set and sends 10% of traffic to it. A CloudWatch alarm watches 5xx errors on each physical target group. In my test, the faulty gateway stayed healthy but returned 502 for two routes. The candidate target group's error alarm fired, CodeDeploy stopped that deployment, automatically restored traffic to the previous task set, and sent notifications. I verified the actual AWS deployment IDs, listener weights, version headers, alarm history, email receipts, and recovered routes.

The failure was real within this **dedicated demo environment**. It did not use `set-alarm-state`, a manual listener edit, or a public fault toggle. The fault release has been removed from the current `demo` branch; its fixture and Git history remain available.

## The system in one picture

```mermaid
flowchart LR
  Browser[Approved client] --> ALB[Application Load Balancer]
  ALB --> A[Target group A]
  ALB --> B[Target group B]
  A --> G[Private Fargate gateway tasks]
  B --> G
  G --> DNS[Cloud Map private DNS]
  DNS --> U[Users mock]
  DNS --> P[Products mock]
  DNS --> O[Orders mock]
  GH[GitHub demo branch] --> CP[CodePipeline]
  CP --> CB[CodeBuild tests and scans]
  CB --> ECR[Immutable ECR image]
  CB --> CD[CodeDeploy task revision]
  CD --> ALB
  ALB --> CW[CloudWatch target group alarms]
  CW --> CD
  CW --> SNS[SNS email]
  CD --> SNS
```

**Two paths to explain:** The request path is client → ALB → gateway → one of three private mock APIs. The release path is GitHub → CodePipeline → CodeBuild → ECR and deployment artifact → CodeDeploy → ECS task set → ALB traffic shift. The alarm and rollback path is ALB target metrics → CloudWatch alarm → CodeDeploy stop and automatic rollback → SNS and pipeline failure notification.

## Explain every layer

| Layer | What it does here | Why it matters |
|---|---|---|
| Go gateway | Routes `/users`, `/products`, `/orders`; forwards path, query and bounded body; returns `/health` and `/version`. | Shows a real API service whose business routes can fail independently of process health. |
| Three mocks | Return JSON identifying their service. Cloud Map names resolve only inside the VPC. | Makes routing and failure visible without external dependencies or customer data. |
| ALB | Internet facing entry point, restricted to the approved client CIDR; holds physical target groups A and B. | Sends controlled percentages to the old and new gateway task sets. |
| ECS Fargate | Maintains two private gateway tasks across two AZs; also runs three private mock tasks. | Provides containers without managing EC2 hosts and supports replacement task sets. |
| ECR | Stores SHA tagged gateway images with immutable tags and deploys by digest. | Ties a running image to an exact Git revision and preserves rollback images. |
| CodePipeline | GitHub source, CodeBuild, then `CodeDeployToECS`. The `demo` branch push trigger is scoped to this private repository. | Makes release steps repeatable and visible; the failed fault deployment makes the pipeline fail even though service recovery succeeds. |
| CodeBuild | Format, vet, Go tests and race tests, artifact tests, govulncheck, Docker build, Trivy scan, ECR push, task definition and AppSpec rendering. | Prevents an untested or fixably high severity image from reaching deployment. A deployment specific bad upstream still passes syntax and unit checks, which is exactly what the operational alarm must catch. |
| CodeDeploy | ECS blue/green deployment with `CodeDeployDefault.ECSCanary10Percent5Minutes`; monitors four alarms and has automatic rollback enabled. | Creates the replacement task set, shifts 10% for five minutes, then promotes it only if monitoring permits. |
| CloudWatch | Two target group error percentage alarms and two p95 latency alarms; dashboard and log groups. | Measures candidate behavior separately even though it receives only 10% of total traffic. |
| SNS and EventBridge | Alarm and CodeDeploy deployment notifications, plus a pipeline FAILED event forwarded to SNS email. | Gives observable evidence that the failed release was detected and reported. |
| Terraform | Bootstrap and runtime modules for network, IAM, compute, observability and pipeline. | Recreates the architecture. Real post release plans reported no drift because CodeDeploy owns gateway task revision and listener action after bootstrap. |

The gateway uses Go `net/http` and `httputil.ReverseProxy`. It accepts only configured upstream URLs, so a request cannot choose an arbitrary destination. The `/health` route checks that the gateway process is serving HTTP; it intentionally does not probe every backend. Each response has `X-Sentinel-Version` and `X-Request-ID`. Logs include route, status, duration, version and an error category, while omitting tokens, bodies and raw query values. A synchronized token bucket limits each gateway process to a configured rate. Explicit multiple upstream URLs use atomic round robin; Cloud Map DNS itself is not a strict round robin guarantee.

On each `demo` branch push, the GitHub Connector supplies the exact commit to CodePipeline. CodeBuild uses that SHA as the image tag and application version. Its build script runs the checks, refuses a retry if that immutable SHA image already exists, scans the image, pushes it to ECR, then resolves its **digest**. It emits `imageDetail.json`, a rendered task definition, AppSpec and scan summaries into an encrypted artifact bucket. The task definition contains the `<IMAGE1_NAME>` image placeholder and AppSpec contains `<TASK_DEFINITION>`; the `CodeDeployToECS` action replaces them, registers a new task definition revision and starts the replacement task set. Its container name is `gateway` on port 8080. A 10% canary is followed by the full traffic shift and an old task set termination wait. A failure during monitoring stops promotion and can automatically restore the previous release.

The private network has two public ALB subnets and two private task subnets in separate AZs. Security groups permit ALB → gateway port 8080 and gateway → mocks port 8080. A single NAT provides demo egress. Workload tasks have no public IP. The admin token is stored in Secrets Manager and injected into the task by the execution role; the application task role grants no AWS API calls. Runtime images use UID 10001 and read only filesystems. The deployment artifacts and state are encrypted and versioned. External TLS is **not yet implemented**: the user approved temporary HTTP restricted to the current client IP. Do not describe the live URL as HTTPS.

Terraform creates and configures the AWS resources. Its bootstrap stack creates the encrypted state bucket, KMS key, ECR repositories and secret metadata. Its runtime stack creates the VPC, security groups, ECS services, ALB, alarms, dashboard and pipeline. CodeDeploy subsequently owns the gateway's task definition and listener traffic action. Terraform ignores only those specific deployment controlled fields; a real plan after each major release and rollback found no unintended changes. The runtime state uses an encrypted S3 backend with lockfiles. This is why an infrastructure plan can be clean even after the running gateway SHA changes.

### Why the alarm catches this particular fault

The fault fixture changes only products and orders to `http://127.0.0.1:9999` in [the release profile](tests/fixtures/fault-release.json). Nothing listens there, so those requests get a connection error and the gateway returns **502**. `/health` and `/users` still return **200**. ALB therefore considers the new tasks healthy and gives them canary traffic. The 502 is generated by the gateway target, so the relevant ALB metric is `HTTPCode_Target_5XX_Count`, divided by the same target group's `RequestCount`:

```text
5xx percentage = 100 × target 5xx count / target request count
Alarm when percentage > 5 for 2 of 2 consecutive 60 second periods
```

The configured CloudWatch expression handles zero error counts with `FILL(err,0)` and an empty request period with `IF(req>0,...,0)`. Each of A and B has its own alarm because A/B are **physical groups whose old/new roles swap after a good deployment**. An overall ALB error percentage could dilute a bad 10% canary. The p95 latency alarms are separate protection and did not cause this rollback. CloudWatch evaluates missing data as not breaching; on an idle target group it can take time for earlier breaching samples to age out. In this test the error alarm returned to OK ten minutes after entering ALARM. CodeDeploy monitors alarms only during the active deployment window. Later faults require alerting and a reviewed recovery action.

## Verified result to quote precisely

Use these exact IDs when opening the console:

| Meaning | ID or value |
|---|---|
| First successful pipeline | `e5f5e37b-2eaa-461b-8340-396b0aa9a05e` |
| First successful deployment | `d-4XUUCB47M` |
| Fault source SHA | `de18e4955a61506adaa93d12a27836aefa95f6ea` |
| Fault pipeline, expected FAILED | `91871f9a-0979-4647-99c6-a3e62b97d2d3` |
| Fault deployment, stopped by alarm | `d-IJ1QIU47M` with `ALARM_ACTIVE` |
| CodeDeploy automatic rollback, SUCCEEDED | `d-6JMPSV47M` |
| Alarm | `sentinel-demo-a-error-rate`, 60.98% and 67.93% in two breaching minutes, above 5% |
| Documented final successful source SHA before this guide | `132de3e907ad80dbc058c9cb211873a0b216b8f3` |
| Its successful pipeline and deployment | `ae72c5f1-e4cf-4d8b-b7fd-e02101264e42` and `d-UP3NLB67M` |

The 35 minute fault test sent **63,000 requests** and recorded **569 expected HTTP failures** while the candidate had canary traffic. The slower route recorder captured **14 HTTP 502 responses** among 1,736 samples; after the rollback drain, 396 consecutive samples were 200 from the restored SHA. A separate 25 minute clean k6 run sent **45,003 requests**, with zero HTTP failures and zero dropped iterations. The last documented clean rollout recorder captured **3,600 of 3,600 HTTP 200 responses**. See the redacted [fault rollout](evidence/local/fault-rollout-summary.json), [alarm metric sample](evidence/local/fault-metric-sample.json), [alarm history](evidence/local/alarm-history.jpg), [automatic rollback capture](evidence/local/automatic-rollback.jpg), [pipeline failure capture](evidence/local/fault-pipeline.jpg), [notification record](evidence/local/rollback-notifications.json), and [clean rollout](evidence/local/documented-clean-rollout-summary.json).

The fault pipeline's FAILED status means **the candidate deployment failed**. The service became healthy because the separate CodeDeploy rollback deployment SUCCEEDED. Show both records together.

## Ten minute exam demo

Prepare the AWS console in `ap-south-1` and a terminal with the repository checked out on `demo`. The live URL is `http://sentinel-demo-1666732090.ap-south-1.elb.amazonaws.com`. It is reachable only from the approved client IP. Check the current AWS account and route access ahead of time. If the IP has changed, use the saved evidence and arrange an authorized restricted ingress update before the exam. Do not widen access to the whole internet.

| Time | Show | Say |
|---|---|---|
| 0:00–1:00 | This page and architecture diagram. | Problem, request path, release path and why a process health check alone misses a broken route. |
| 1:00–2:30 | Repository `README.md`, `deploy/release.json`, `deploy/appspec.yaml`, `deploy/taskdef.template.json`, `deploy/buildspec.yml`. | The current profile uses valid private DNS and port 8080. The AppSpec points CodeDeploy at the ECS task, while the build renders a task definition and immutable image digest. |
| 2:30–3:30 | Terminal live smoke. | Show `/version` SHA and 200 on all three business routes. The mock JSON identifies the backend. |
| 3:30–4:30 | CodePipeline `sentinel-demo`, latest successful execution. | Source → tested/scanned build → CodeDeploy. Show green stages and SHA. |
| 4:30–6:00 | CodeDeploy `d-IJ1QIU47M`. | Explain replacement tasks were healthy, 10% traffic reached them, then CodeDeploy stopped on `sentinel-demo-a-error-rate`. Point to its **Rollback deployment status: Succeeded**, ID `d-6JMPSV47M`. |
| 6:00–7:00 | CloudWatch alarm history or [saved image](evidence/local/alarm-history.jpg). | At 22:57 IST on 13 December, two 60 second periods crossed 5%; alarm changed OK → ALARM. At 23:07 IST it returned to OK. |
| 7:00–8:00 | CodePipeline fault execution and SNS email evidence. | The fault pipeline failed as expected. SNS delivered alarm, pipeline failure and rollback success messages to the configured recipient. Do not display personal email or unsubscribe tokens in a public presentation. |
| 8:00–9:00 | ECS `gateway` task sets, ALB listener, live smoke. | Show the new clean revision is PRIMARY, two tasks run, current routes are 200, all alarms OK. |
| 9:00–10:00 | Terraform plan evidence and cost/security limitations. | Show the real plan reports no drift after CodeDeploy. Explain the one NAT, one mock task per service, restricted HTTP, and pending full calculator/TLS/teardown. |

Safe terminal commands from the repository root:

```bash
export AWS_PROFILE=default AWS_REGION=ap-south-1
aws sts get-caller-identity --query '{account:Account,arn:Arn}'
BASE_URL=http://sentinel-demo-1666732090.ap-south-1.elb.amazonaws.com bash scripts/smoke.sh
curl -sS http://sentinel-demo-1666732090.ap-south-1.elb.amazonaws.com/version
aws codepipeline list-pipeline-executions --pipeline-name sentinel-demo --max-items 5 --query 'pipelineExecutionSummaries[].{id:pipelineExecutionId,status:status}'
aws deploy get-deployment --deployment-id d-IJ1QIU47M --query 'deploymentInfo.{status:status,error:errorInformation,rollback:rollbackInfo}'
aws deploy get-deployment --deployment-id d-6JMPSV47M --query 'deploymentInfo.{status:status,creator:creator}'
aws cloudwatch describe-alarm-history --alarm-name sentinel-demo-a-error-rate --history-item-type StateUpdate --max-records 5 --query 'AlarmHistoryItems[].{time:Timestamp,summary:HistorySummary}'
aws ecs describe-services --cluster sentinel-demo --services gateway --query 'services[0].taskSets[].{status:status,taskDefinition:taskDefinition,running:runningCount}'
terraform -chdir=infra/environments/demo plan -detailed-exitcode -input=false
```

For the listener, read the current ARN from Terraform, then describe the default action. Expect the active physical group to vary between deployments:

```bash
LISTENER_ARN=$(terraform -chdir=infra/environments/demo output -raw listener_arn)
aws elbv2 describe-listeners --listener-arns "$LISTENER_ARN" --query 'Listeners[0].DefaultActions[0].ForwardConfig.TargetGroups[].{arn:TargetGroupArn,weight:Weight}'
```

The Terraform plan needs access to its configured private backend. Exit code 0 means no changes; 2 means a proposed change and needs inspection; 1 means an error. Never run `terraform apply` or `make destroy` as a casual demo action. A new Git commit to `demo` triggers another paid build and deployment, so show historical fault evidence during a short oral exam.

Run the identity check privately before projecting the screen, because it prints account details.

### If the evaluator asks for a fresh rollback

Reserve at least 25–35 minutes and verify permission, account, credits, SNS subscription, current stable SHA, all alarms OK, and restricted load access. Follow [the incident runbook](docs/runbook.md) step by step. Start continuous k6 load **before** the fault commit. Copy the explicit fault fixture into `deploy/release.json`, review the two wrong loopback upstreams, commit/push to the isolated `demo` branch, and let CodeDeploy own the shift. Record source SHA, deployment ID, 502s, target group alarm transition, `ALARM_ACTIVE`, automatic rollback ID, healthy restored routes, notifications and Terraform drift. Finally restore the stable profile, commit/push, and wait for that clean pipeline to succeed. Avoid this full replay if only ten minutes are available; the saved records are real and sufficient to explain the completed test.

## Common viva questions

1. **Why did health pass?** `/health` proves gateway process readiness, while products/orders depend on separate upstream connections. Their configured loopback port failed after startup.
2. **Why use two target groups?** CodeDeploy needs separate old and replacement routing and health. After promotion, physical A/B roles swap, so both groups need alarms.
3. **Who performed rollback?** CloudWatch changed alarm state. CodeDeploy saw its attached alarm, stopped the fault deployment and created the new rollback deployment. The application and Terraform did not move traffic.
4. **Why did tests pass for a faulty release?** The bad URL was syntactically valid and deployment specific. Tests checked code and artifact validity; production ALB metrics detected the real routing failure.
5. **Why target 5xx?** The gateway produced the 502, so the ALB target error metric reflected it. A load balancer generated 5xx metric would measure a different failure source.
6. **Why an immutable digest?** SHA tags link source to build, while the digest fixes the exact image bytes used by the ECS task definition.
7. **What prevents a false rollback claim?** The records show the exact alarm history, `ALARM_ACTIVE` error, automatically created rollback ID, rollback SUCCEEDED, listener restoration, stable PRIMARY task set, healthy version headers and received notifications.
8. **What is not production complete?** The temporary endpoint uses restricted HTTP; one NAT and one task per mock reduce availability; rate limits are per task; full cost calculator and post evaluation teardown are pending.

For deeper questions use [viva notes](docs/viva.md), [security](docs/security.md), [cost worksheet](docs/cost.md) and [runbook](docs/runbook.md). Do not promise a mark; show the measured evidence and state the limits clearly.

## AWS references

- [ECS deployments through CodeDeploy](https://docs.aws.amazon.com/codedeploy/latest/userguide/deployment-steps-ecs.html)
- [CodeDeploy alarm monitoring](https://docs.aws.amazon.com/codedeploy/latest/userguide/monitoring-create-alarms.html)
- [CodePipeline ECS blue/green action](https://docs.aws.amazon.com/codepipeline/latest/userguide/action-reference-ECSbluegreen.html)
- [CloudWatch missing data evaluation](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/alarms-and-missing-data.html)

# Implementation status

Sentinel is implemented and running in the authorized AWS demo account in ap-south-1. The private source repository is https://github.com/ayushi-work/sentinel-uc13, branch demo. Cloud infrastructure is provisioned, but the source connection is AVAILABLE, but its Source action cannot retrieve the private repository. A commit-triggered build/deployment and real automatic rollback have not yet run.

## Verified work

| Check | Actual result | Evidence |
|---|---|---|
| Go tests, race detector, format and vet | Pass on Go 1.26.12, including the duplicate-header regression test | evidence/local/application-tests-current.txt |
| Task renderer | Two Python tests pass | evidence/local/application-tests-current.txt |
| Initial native container integration | Stable, fault and explicit stable restoration passed on the earlier baseline | evidence/local/container-integration.txt |
| Cloud loopback fault configuration | Production image passes health 200 and selected route 502 checks locally | evidence/local/loopback-fault-test.txt |
| Final linux/amd64 integration | Stable, fault and restoration pass, including single authoritative version/request headers, body/query forwarding, admin auth, health and runtime restrictions | evidence/local/container-integration-amd64.txt and container-summary-linux-amd64.json |
| Local k6 load | 903 requests, zero HTTP failures, zero dropped iterations | evidence/local/container-integration-amd64.txt |
| Image scan gate | Stable, fault and mock amd64 images pass fixable HIGH/CRITICAL policy | evidence/local/trivy-amd64-*.json |
| Go vulnerability scan | No vulnerabilities found during the production image bootstrap | private evidence/raw/bootstrap-images.txt |
| Production images | Both immutable SHA images scanned and pushed to project ECR repositories | private evidence/raw/bootstrap-images.txt |
| Bootstrap/runtime apply | Applied, including repairs for AWS-specific validation behavior | private evidence/raw/bootstrap-apply.txt and runtime-repair-apply-final.txt |
| Real Terraform drift plan | No changes | private evidence/raw/cloud-drift-plan.txt |
| Mocked Terraform plans | Demo HTTP, HA HTTPS and endpoint-only egress all pass | evidence/local/terraform-plan-tests-current.txt |
| Cloud API smoke | Health, version, users, products, orders and secret-injected admin access pass | evidence/local/cloud-baseline.json |
| Cloud load baseline | 1,803 requests, zero HTTP failures and zero dropped iterations | evidence/local/cloud-load-baseline.txt |
| Gateway placement | Two healthy tasks across ap-south-1a and ap-south-1b | evidence/local/cloud-placement.json |
| CloudWatch | Four target-group alarms configured, metric math returns baseline values, dashboard exists | evidence/local/cloud-metric-baseline.json and cloud-alarm-baseline.json |
| SNS subscription | Confirmation email received and subscription confirmed for the intended topic | private AWS/Gmail verification, subscription state in collected evidence |
| CodeDeploy group | ECS canary 10%/5min, both target groups and all four alarms attached, automatic rollback enabled | private AWS API evidence |
| Pipeline | Source/Build/Deploy resources created, source attempt reports connection unavailable | private pipeline evidence, private repository access remains blocked |

The live URL is http://sentinel-demo-1666732090.ap-south-1.elb.amazonaws.com and ingress is restricted to the approved client IP. Public source/evidence omit credentials, secret values, state, account-specific configuration and raw cloud logs. Private raw evidence is excluded from Git and the source archive.

## Decisions and corrections

Go 1.26.12 is pinned for compatibility with govulncheck v1.11.0. The builder/runtime images are digest-pinned. Terraform is 1.16.1 and the AWS provider is 6.75.0 with committed cross-platform checksums.

Real container testing exposed duplicate version headers. The proxy now strips upstream copies while preserving its single authoritative response headers, with a regression test. Compose now builds the shared mock image once, avoiding concurrent export collisions. The k6 generator runs natively on the host while the application is tested as linux/amd64. The first fully emulated generator dropped iterations, and the corrected run passed the unchanged zero-drop threshold.

AWS required supported SNS policy actions and unique statement IDs. Both were corrected and applied. The gateway's rolling-service stability waiter was disabled because CODE_DEPLOY reports task sets instead of rolling deployments. Its PRIMARY task set and ALB target health were checked directly before preserving the existing healthy service. Backend rolling-service waiters remain enabled. Cloud Map custom health configuration is omitted to match actual ECS-managed registration and avoid unwanted replacements. Mock task health is UNKNOWN without container probes, while their business routes pass live tests. The cloud fault fixture uses loopback port 9999 for products/orders so connection refusal yields 502 without broadening the 8080-only security groups. Wrong backend ports across the private SG boundary would time out with 504.

The user approved temporary HTTP restricted to the client IP. External TLS remains unmet. ALB-to-task traffic is also HTTP. The demo uses one NAT gateway and one task per mock service. Gateway autoscaling remains deferred. The rate limiter is per task. Customer-managed KMS protects state/artifacts/ECR/secret storage, while application logs use AWS service encryption. Secret values were created outside Terraform, injected by ARN and never committed.

## Remaining gates

1. The sentinel-demo-github connection is AVAILABLE. Source attempts failed with No Branch for demo and No Commit for an exact SHA independently verified through GitHub. The user confirmed selecting ayushi-work/sentinel-uc13, but effective repository read access through the AWS connection is still failing. Inspect the installation actually bound to this AWS connection and its GitHub repository/permission settings. This is the current blocker, and no build or deployment has started. No passwords or access keys should be sent in chat.
2. After connection status becomes AVAILABLE, run the commit-triggered successful release, then the isolated faulty release under continuous load. Collect actual CodeDeploy alarm-driven rollback, stable SHA recovery, pipeline status and notification receipts. Local restoration evidence is explicitly manual and does not prove AWS automatic rollback.
3. Complete a full AWS Pricing Calculator export/share link. Verified Mumbai Price List rates and a core cost scenario are in docs/cost.md, but the subtotal excludes several managed-service charges.
4. After the final evaluation and explicit teardown authorization, remove the dedicated resources and verify residual resources and billing. Nothing has been destroyed. The stack remains running and consuming credits, with core infrastructure roughly $4/day plus builds, storage, telemetry, secrets and other services. Credits are not a hard spending cap.

Runtime Terraform state uses the encrypted, versioned S3 backend with lockfiles. Bootstrap local state is protected and excluded from Git. The SNS email subscription is already confirmed. The source installation binding and effective private repository access must be checked through the account owner's GitHub/AWS console session.

## Pipeline test attempt after connection activation

The connection was verified AVAILABLE. A benign release was pushed. The pipeline was refreshed and then configured through Terraform with an explicit demo-branch push trigger and the documented scoped s3:ListBucket permission. A diagnostic manual run failed with No Branch; another run supplied an exact commit SHA and failed with No Commit. The same SHA and branch were verified through GitHub. See evidence/local/pipeline-source-diagnostic.json. These executions are source-access failures, and do not establish build/deploy or rollback success.

The EventBridge → SNS pipeline-failure path delivered real email for both failed executions. Received event IDs/times are in evidence/local/pipeline-failure-notifications.json. Existing application version remains the initial stable release. Continuous load was stopped intentionally after 13,380 requests with zero HTTP failures and zero dropped iterations. No faulty cloud release was deployed. Runtime resources remain running.

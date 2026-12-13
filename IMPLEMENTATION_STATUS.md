# Implementation status

The local application and deployment source are implemented. The cloud environment has not been created. No account resources, notifications, fault releases or teardown operations were executed.

## Completed

- Go gateway with validated startup configuration, prefix routing, explicit upstream round robin, timeouts, bounded bodies, structured request logs, process health, version headers, per-task rate limits, protected admin status and graceful shutdown.
- Shared users/products/orders mock binary, non-root Dockerfiles, stable/fault Compose configuration, k6 scenario and real-binary integration runner.
- Modular Terraform for state/ECR bootstrap, two-AZ networking, three SG boundaries, private Fargate services, Cloud Map, ALB target groups, encrypted artifacts, CodeBuild/CodePipeline/CodeDeploy, four physical target-group alarms, dashboard and SNS/EventBridge integration.
- Shared task definition rendering, immutable image build scripts, Go and image scanner gates, read-only AWS evidence collection and residual-resource inspection.
- Setup/runbook, security decisions, cost worksheet, rubric map and viva preparation. Local Git feature branch with meaningful commits, no remote configured or push performed.

## Verified with actual output

| Check | Result | Evidence |
|---|---|---|
| Go unit tests and race detector | Passed on final Go 1.26.12 | evidence/local/application-tests.txt |
| Format and go vet | Passed | evidence/local/application-tests.txt |
| Task artifact renderer tests | 2 passed | evidence/local/application-tests.txt |
| Real binary stable/fault integration | Passed, distinct versions, health 200 and expected route 502, admin auth, embedded healthcheck and SIGTERM | evidence/local/application-tests.txt |
| govulncheck v1.11.0 | No vulnerabilities found | evidence/local/govulncheck.txt |
| Terraform bootstrap/runtime validation | Passed | evidence/local/terraform-tests.txt |
| Terraform mocked plans | Demo HTTP, HA HTTPS and endpoint-only egress passed | evidence/local/terraform-plan-tests.txt |
| Compose configuration | Stable and fault profiles parse successfully | evidence/local/config-checks.txt |
| Shell syntax | All scripts pass bash -n | evidence/local/config-checks.txt |
| Linux amd64 static compile | Built successfully | evidence/local/linux-build.txt |

Terraform mock plans use test identities and never contact an AWS account. They are configuration tests, without real IAM, service quota or runtime guarantees. Container metadata resolution does not establish that images build or run.

## Decisions and limitations

The final toolchain is Go 1.26.12, the supported previous release line, because govulncheck v1.11.0 could not parse new Go 1.27 standard-library generic methods. Tests/scans pass with the selected compatible pair. Docker builder/runtime images are digest-pinned. Terraform is 1.16.1 and AWS provider is 6.75.0 with Darwin ARM64 and Linux AMD64/ARM64 checksums.

Terraform uses native JSON configuration files to keep the modular structure consistent. Secret values are excluded from Terraform and must be populated securely after bootstrap. An existing authorized CodeConnections ARN and issued ACM certificate/domain are inputs. Optional gateway autoscaling is deferred to keep the demonstration stable. Customer-managed encryption is configured for state, artifacts, ECR and the admin secret, while application logs use AWS service encryption. Demo uses a single NAT and single backend replicas. These choices are documented in docs/.

## Blocked and pending

1. Docker engine is unavailable. Docker Desktop fails to launch with a missing-executable macOS error. Image builds, Trivy image scans and Compose container smoke remain unverified. Real-binary smoke and Compose configuration checks succeeded.
2. AWS profile/account and approved budget, source repository/branch and authorized GitHub connection, notification email, and certificate/domain or temporary restricted HTTP decision have not been supplied. A real Terraform account plan and Pricing Calculator estimate remain pending.
3. Phases 4–6 require bootstrap image publication, real ECS/ALB deployment, secret injection, successful commit-triggered release, measured alarms, automatic CodeDeploy rollback and actual notification receipt. Those evidence items are missing.
4. Cost and cleanup evidence require the authorized real deployment and eventual approved teardown. No simulated AWS evidence is included.

See docs/cloud-setup.md for exact deployment commands and docs/runbook.md for the staged demonstration. The requested account details are needed before creating the cloud plan. Never send access keys in chat.

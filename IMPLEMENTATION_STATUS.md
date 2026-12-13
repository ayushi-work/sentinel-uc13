# Implementation status

Sentinel is implemented in the authorized AWS demo account in ap-south-1. The private repository is [ayushi-work/sentinel-uc13](https://github.com/ayushi-work/sentinel-uc13), branch `demo`. The GitHub repository-scoped AWS Connector installation is working. The stack remains active for evaluation.

## Verified cloud release and rollback

| Check | Observed result | Evidence |
|---|---|---|
| Stable GitHub push | SHA `5d56c4560a9b76e488965371cd52026acc05993f` started pipeline execution `e5f5e37b-2eaa-461b-8340-396b0aa9a05e` | Private AWS pipeline snapshots |
| Stable build | CodeBuild `sentinel-demo:f1d918e3-7734-45fb-9269-226042253d6c` passed tests, race detector, vet, govulncheck, Trivy, image push and artifact upload | Private build logs and snapshots |
| Stable deploy | CodeDeploy `d-4XUUCB47M` and pipeline succeeded. Listener weights moved 100/0 to 90/10 to 0/100. New gateway task definition revision 2 became PRIMARY with two tasks. | `evidence/local/stable-rollout-summary.json`, private AWS snapshots |
| Stable load | k6 sent 54,003 requests in 30 minutes, zero HTTP failures and zero dropped iterations. Route observer recorded 3,600 responses, all 200. | Private `evidence/raw/installed-stable-load.txt`, `evidence/local/stable-rollout-summary.json` |
| Post-deploy Terraform plan | Real backend plan reported no changes after CodeDeploy promoted the new task set. | Private `evidence/raw/post-stable-terraform-plan.txt` |
| Fault source | SHA `de18e4955a61506adaa93d12a27836aefa95f6ea` started execution `91871f9a-0979-4647-99c6-a3e62b97d2d3`. The fixture kept `/health` and users working while products/orders used refused loopback port 9999. | `deploy/release.json` history, fixture and private pipeline snapshots |
| Fault build | CodeBuild `sentinel-demo:58924b76-e46a-49b2-a99a-e6b0c10c72d6` succeeded with tests/scans intact. An earlier fault attempt failed a test that assumed the selected release was always stable; its test was corrected to validate both explicit profiles. | Private build logs and pipeline snapshots |
| Fault canary | CodeDeploy `d-IJ1QIU47M` shifted 10% to faulty task definition revision 3. The observer saw faulty SHA responses and 502 on selected routes. | Private `evidence/raw/fault-rollout/`, console screenshot |
| Alarm | Target group A 5xx alarm crossed the 5% threshold on two consecutive 60-second periods, with 60.98% and 67.93%, then changed to ALARM. | `evidence/local/fault-metric-sample.json`, private alarm history and SNS email |
| Automatic rollback | CodeDeploy stopped the fault with `ALARM_ACTIVE` and created rollback `d-6JMPSV47M`, which succeeded. Listener returned to stable target group B at 100%; stable revision 2 remained PRIMARY with two tasks. The fault pipeline failed as expected. | Private AWS API snapshots, console screenshot and SNS emails |
| Notification | The designated email received CloudWatch ALARM, CodePipeline FAILED and CodeDeploy rollback SUCCEEDED notifications. | Private Gmail verification |
| Fault load | The controlled 35-minute k6 run sent 63,000 route requests. It recorded 569 expected HTTP failures while the faulty canary had traffic, then continued through rollback and the next clean canary. | Private `evidence/raw/fault-load.txt` |
| Clean restoration | SHA `77781356c6d5acaf19af5881ff6731808c97d93e` passed pipeline `5c86b67d-a731-430b-a9fc-4d573de06036` and CodeDeploy `d-SEJH5M47M`. Gateway task definition revision 4 became the only PRIMARY task set with two running tasks. All four alarms returned to OK. | `evidence/local/clean-rollout-summary.json`, `evidence/local/clean-release-smoke.json`, private AWS snapshots |
| Clean routes and IaC | The route observer captured 1,388 responses, all 200, across 0/100, 10/90 and 100/0 listener weights. Smoke checks returned 200 on five endpoints with the clean SHA. A real Terraform plan after release reported no changes. | `evidence/local/clean-rollout-summary.json`, `evidence/local/clean-release-smoke.json`, private Terraform plan |
| Documented release | SHA `132de3e907ad80dbc058c9cb211873a0b216b8f3` passed pipeline `ae72c5f1-e4cf-4d8b-b7fd-e02101264e42` and CodeDeploy `d-UP3NLB67M`. Gateway revision 5 became the sole steady PRIMARY task set with two tasks; all four alarms were OK. Its route observer recorded 3,600/3,600 responses at 200. A 25-minute k6 run sent 45,003 requests with zero HTTP failures or dropped iterations. Final live smoke passed and the real Terraform plan again reported no changes. | `evidence/local/documented-clean-rollout-summary.json`, private `evidence/raw/clean-load.txt` and Terraform plan |

The live URL is `http://sentinel-demo-1666732090.ap-south-1.elb.amazonaws.com` and ingress is restricted to the approved client IP. HTTP was approved for this temporary demo. External TLS remains unmet. Public source and evidence omit credentials, secret values, Terraform state and raw cloud logs. Private raw evidence is excluded from Git and the source archive.

## Local and infrastructure verification

Go tests, race tests, format and vet passed on Go 1.26.12. The final linux/amd64 container integration covered stable, fault and explicit local restoration, header uniqueness, body/query forwarding, admin auth, health and runtime restrictions. Local k6 passed 903 requests with zero HTTP failures or drops. Trivy and govulncheck gates passed in the successful cloud builds. The two gateway tasks run across two AZs in private subnets, with three private mock services. CloudWatch has four target group error and latency alarms and a dashboard. SNS email subscription was confirmed. Terraform runtime uses an encrypted, versioned S3 backend with lockfiles.

Go 1.26.12, Terraform 1.16.1, AWS provider 6.75.0 and the production image digests are pinned. The proxy regression test prevents duplicate version headers. The cloud fault uses loopback port 9999 to produce 502 without widening security groups. One NAT gateway, single mock tasks and deferred gateway autoscaling are documented demo trade-offs. The rate limiter is per task. Customer-managed KMS protects state, artifacts, ECR and the admin secret. Logs use AWS service encryption.

## Remaining work

1. Complete a full AWS Pricing Calculator share/export. Verified Mumbai Price List rates and a core cost scenario are in `docs/cost.md`; the subtotal excludes some managed-service charges.
2. After the evaluation and explicit teardown authorization, remove the dedicated resources and verify residual resources and billing. The running stack consumes credits. Credits are not a hard spending cap.

Earlier CodeConnections `No Branch` and `No Commit` failures were caused by the missing GitHub AWS Connector installation, even though the connection itself showed AVAILABLE. The account owner installed it for only `ayushi-work/sentinel-uc13`; subsequent push-triggered source actions succeeded. Diagnostic records are in `evidence/local/pipeline-source-diagnostic.json`. The deliberately faulty release was a controlled test against this dedicated demo stack. No manual alarm-state injection or manual traffic shift was used.

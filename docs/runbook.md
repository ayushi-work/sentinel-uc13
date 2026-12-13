# Demo and incident runbook

Use only the dedicated approved demo environment. Confirm AWS identity, region, budget, source connection AVAILABLE, SNS confirmation, issued certificate if TLS, immutable images, stable ECS services, healthy ALB and baseline alarms. Export BASE_URL using the real certificate hostname. Run `BASE_URL=https://YOUR_HOST bash scripts/smoke.sh`.

Start load before deploying. With k6 installed, use `BASE_URL=https://YOUR_HOST DURATION=20m k6 run tests/load.js`. The default is 10 iterations/s with three route GETs per iteration. Confirm there are no dropped iterations or limiter 429s. Sampled version logs prove traffic distribution, but do not establish exact impacted request counts. Use STABLE=true for a separate baseline test, since the intentional fault must continue through errors.

First deploy a benign reviewed change on the dedicated source branch. Capture pipeline execution ID, ECR digest, deployment ID, weighted listener, task sets and final successful SHA. Verify all routes serve that SHA. Wait for old task termination and run a Terraform drift plan. This first success demonstrates physical target-group roles swapping.

After explicit failure-release authorization, copy tests/fixtures/fault-release.json to deploy/release.json, inspect the two changed upstreams, commit and push on the demo branch. Normal unit tests stay intact. The build renders this release configuration into the task template. Health stays 200 while products/orders fail with 502. No public fault toggle exists.

Watch each physical target group's 5xx percentage. Errors use `IF(req>0,100*FILL(err,0)/req,0)` over target 5xx counts and request counts, at matching LoadBalancer and TargetGroup dimensions. Alarms use two breaching 60-second periods above 5%. Latency alarms use p95 above one second with low samples evaluated. Missing data is not breaching, so idle groups cannot prove correctness. Require real traffic. Validate metric math using actual CloudWatch datapoints and history. If five minutes proves insufficient for detection, increase the CodeDeploy canary configuration to the 15-minute variant in a reviewed infrastructure change before retrying.

On ALARM, inspect CodeDeploy get-deployment errorInformation and rollbackInfo. CodeDeploy should stop the candidate and restore the previously stable task set. Never use set-alarm-state or manually move ALB traffic to present automatic recovery. Pipeline FAILED can accompany healthy recovered service. Collect the actual notification receipt and deployment failure cause.

After recovery, smoke every route and check the stable version against the most recent successful release. Inspect task sets and target health, then wait for alarms to clear through normal evaluation. Record UTC/local timestamps and measured impact. Revert the fault source commit on the demo branch before any subsequent release. Save a real drift plan.

If recovery does not happen, inspect traffic volume, 429s, A/B dimensions, alarm membership, IAM errors and the CodeDeploy active monitoring window. Do not keep publishing fault releases without stabilizing and reviewing the cause. Outside the deployment monitoring window, alarms are alerts only. Manual redeployment of a known stable version needs operational authorization and must be labelled manual recovery.

Use collect-evidence.sh with CLUSTER, LISTENER_ARN, APPLICATION, DEPLOYMENT_GROUP, TARGET_GROUP_ARNS and ALARM_NAMES. Optional DEPLOYMENT_ID, PIPELINE, PIPELINE_EXECUTION_ID, ECR_REPOSITORY and LOG_GROUP collect deeper evidence. Raw output is private and ignored by Git. Redact before publication.

For local connection failures, check mock SERVICE_NAME and upstream URLs. For 401, check secret injection without logging the token. For container health failures, invoke the embedded healthcheck subcommand. For ECS image pulls, inspect NAT/endpoint routes, ECR permissions and platform architecture. For pipeline template failures, inspect the shared renderer tests and preserve IMAGE1_NAME and TASK_DEFINITION placeholders.

The cloud fault fixture sends products/orders to loopback port 9999, where nothing listens. This produces immediate 502 responses without changing private security groups. Using backend DNS at port 9999 would be dropped by the required 8080-only SG rules and produce timeout 504 responses instead. The local Compose fixture still uses wrong backend ports on its isolated bridge. Both are isolated fault configurations, without a public toggle.

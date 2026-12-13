# Evidence index

Local verification outputs are under local/. They document actual commands and outcomes only. Live ECS baseline checks, a successful pipeline deployment, an alarm-driven automatic rollback and AWS Price List rates are recorded. Private raw Terraform, AWS API and console screenshot evidence lives under ignored raw/. A final Pricing Calculator export and cleanup evidence remain pending. The SNS subscription and alarm, pipeline failure and rollback emails were received and verified for the intended project topic.

For cloud evaluation, collect architecture and real placement as 01-architecture, Terraform plan/apply as 02-terraform, successful pipeline as 03-pipeline, ECS task sets/listener weights as 04-blue-green, candidate healthy plus route 502 as 05-fault, real alarm history/dashboard as 06-alarm, CodeDeploy automatic rollback plus stable SHA as 07-rollback, received SNS messages as 08-notifications, TLS/IAM/scan reports as 09-security, calculator export as 10-cost and verified teardown as 11-cleanup.

The collector writes unredacted AWS output under ignored raw/ with directory mode 700. Review and redact account identity, email addresses, internal URLs, tokens and signed URLs before moving any evidence into a public repository. Capture timestamps in UTC and Asia/Kolkata and distinguish sampled request counts from exact measurements. Screenshots and video must come from the actual environment.

Shareable console captures from the live test are `local/fault-pipeline.jpg`, `local/automatic-rollback.jpg`, and `local/alarm-history.jpg`. The corresponding redacted measurements are `local/fault-rollout-summary.json`, `local/fault-metric-sample.json`, `local/rollback-notifications.json`, `local/clean-rollout-summary.json`, and `local/clean-release-smoke.json`.

The documented final clean release also has `local/documented-clean-rollout-summary.json`. Its private 25-minute k6 result is `raw/clean-load.txt` with 45,003 requests, zero failures and zero dropped iterations.

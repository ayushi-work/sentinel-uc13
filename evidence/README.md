# Evidence index

Local verification outputs are under local/. They document actual commands and outcomes only. There are no AWS deployment screenshots, notifications, cost exports or cleanup claims.

For cloud evaluation, collect architecture and real placement as 01-architecture, Terraform plan/apply as 02-terraform, successful pipeline as 03-pipeline, ECS task sets/listener weights as 04-blue-green, candidate healthy plus route 502 as 05-fault, real alarm history/dashboard as 06-alarm, CodeDeploy automatic rollback plus stable SHA as 07-rollback, received SNS messages as 08-notifications, TLS/IAM/scan reports as 09-security, calculator export as 10-cost and verified teardown as 11-cleanup.

The collector writes unredacted AWS output under ignored raw/ with directory mode 700. Review and redact account identity, email addresses, internal URLs, tokens and signed URLs before moving any evidence into a public repository. Capture timestamps in UTC and Asia/Kolkata and distinguish sampled request counts from exact measurements. Screenshots and video must come from the actual environment.

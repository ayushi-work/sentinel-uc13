# Sentinel (UC13): ECS blue/green deployment with alarm-based auto rollback

**Problem:** a faulty release once ran for hours before anyone noticed. **Solution:** every release goes out as a canary (10% of traffic first). If error metrics rise, CloudWatch trips an alarm and CodeDeploy rolls back by itself. We get an email.

## Architecture

```mermaid
flowchart LR
  Dev[git push] --> GH[GitHub]
  GH --> CP[CodePipeline]
  CP --> CB[CodeBuild: test, build, scan on push]
  CB --> ECR
  CB --> CD[CodeDeploy blue/green canary]
  User --> ALB
  subgraph VPC [Default VPC, 2+ AZs]
    ALB[ALB :80] --> Blue[Target group blue]
    ALB --> Green[Target group green]
    Blue --> T1[Fargate task, AZ a]
    Blue --> T2[Fargate task, AZ b]
    Green --> T3[New tasks]
  end
  CD --> ALB
  ALB -. 5xx metric .-> CW[CloudWatch alarm]
  CW -- stops and rolls back --> CD
  CW --> SNS --> Email
  CP --> SNS
  CD --> SNS
```

Data flow: users hit the ALB. It forwards to the **blue** (live) target group. During a release CodeDeploy starts the new version in **green**, sends it 10% of traffic for 5 minutes, then the rest. The alarms watch 5xx counts on both groups. If one fires, CodeDeploy sends all traffic back to the old version.

| Where | What |
|---|---|
| `app/main.go` | The app. `/` returns greeting and version, `/health` is always OK. With `FAULT=true`, `/` returns 500. Unit tests in `main_test.go` |
| `app/Dockerfile` | Runs `go vet` and `go test`, then builds a small non-root image |
| `deploy/buildspec.yml` | CodeBuild steps: build image, push to ECR, fill in `taskdef.json` |
| `deploy/taskdef.json`, `deploy/appspec.yaml` | The ECS task definition and CodeDeploy instructions (the "pipeline artifacts") |
| `infra/*.tf` | All AWS resources: `network.tf`, `ecs.tf`, `deploy.tf`, `pipeline.tf`, `monitoring.tf`. Variables in `main.tf` |
| `scripts/load.sh` | Sends steady traffic so the alarm has data during a canary |

## Why these choices (Well-Architected)

- **Reliability:** 2 tasks across AZs, ALB health checks replace failed tasks, canary plus automatic rollback limits the blast radius.
- **Security:** no access keys anywhere (every service uses an IAM role); each role only gets the permissions it needs; the app's config is an encrypted SSM SecureString; tasks only accept traffic from the ALB; ECR scans images on push; the artifact bucket is KMS-encrypted and private.
- **Operational excellence:** everything is in Terraform and in Git, the deploy is automated, the CloudWatch dashboard shows errors and requests.
- **Cost:** small Fargate tasks (0.25 vCPU / 0.5 GB), no NAT gateway, 7-day log retention, everything tagged, one command to destroy.
- **Performance:** a tiny static Go binary starts instantly.

## Set up

Needs Terraform and the AWS CLI logged in (for example `aws sso login`, no keys).

```sh
cd infra
terraform init
terraform apply -var alert_email=you@example.com
```

Then, once:
1. Confirm the SNS subscription email AWS sends you.
2. (Skip this if you already have an approved GitHub connection: pass `-var connection_arn=<arn>`.) In the AWS console, CodePipeline, Settings, Connections: open the connection from the `github_connection` output and click **Update pending connection**. A GitHub owner of the repository must approve it.
3. Make sure `github_branch` (default `main`) is the branch you push to, or pass `-var github_branch=...`.

Push a commit. The pipeline runs, and the placeholder container is replaced by our app. Open the `url` output.

## Demo script

1. **Good release:** push a change. In CodeDeploy watch 10% of traffic move, then 100%. The page shows the new version.
2. **Start load** (so the alarm has data): `scripts/load.sh <url>`.
3. **Broken release:** set `"FAULT"` to `"true"` in `deploy/taskdef.json`, commit and push. The canary returns 500s, the alarm goes into ALARM within a few minutes, CodeDeploy stops and rolls back, and the URL still shows the good version.
4. **Show:** the CodeDeploy deployment (status: rolled back), the alarm history, the dashboard, the emails (alarm, rollback, pipeline), and the pipeline run.
5. Revert the commit to go back to a healthy release.

Put screenshots in `evidence/` (rollback, alarm history, notification email).

## Cost estimate (ap-south-1, running 24/7; we run it for hours)

Check with the [AWS Pricing Calculator](https://calculator.aws) and export the estimate to `evidence/`.

| Item | Approx. per month |
|---|---|
| ALB | $20 |
| 2 Fargate tasks (0.25 vCPU / 0.5 GB), more during a canary | $15 |
| Pipeline, builds, ECR, logs, SNS, alarms, dashboard | $5 |

Roughly $40 a month, so about $0.06 an hour. The demo costs a few dollars.

## Clean up (required after the demo)

```sh
cd infra && terraform destroy -var alert_email=x
```

The ECR repository and S3 bucket are emptied automatically. Check the console for leftovers and save a screenshot as evidence.

## Known limits

- **Plain HTTP:** HTTPS needs a domain and an ACM certificate. We chose not to buy one for the demo.
- **Public IPs on tasks:** the default VPC has no NAT gateway, which would cost about $35 a month. The task security group still blocks everything except the ALB.
- **Local Terraform state:** fine for one person. A team should use an S3 backend.
- **Vulnerability scanning** is ECR scan-on-push (results in the console), and it does not block releases.
- The alarm only protects a release while CodeDeploy is monitoring it, and it needs traffic.

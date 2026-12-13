# Sentinel (UC13): ECS blue/green deployment with alarm-based auto rollback

A tiny Go web server is released to AWS ECS (Fargate) as a canary: 10% of traffic goes to the new version first. If a CloudWatch alarm sees 5xx errors during the canary, CodeDeploy rolls back to the old version automatically.

## How it works

```
git push -> GitHub Actions -> build image -> ECR
                           -> CodeDeploy starts a blue/green release on ECS
Users -> ALB -> blue target group  (current version)
              -> green target group (new version, 10% for 5 min, then 100%)
CloudWatch alarm (5xx >= 5 in 1 min) -> CodeDeploy stops and rolls back, SNS emails us
```

| File | What it is |
|---|---|
| `app/main.go` | The app. `/` returns the version, `/health` is always OK. If env `FAULT=true`, `/` returns 500. |
| `app/Dockerfile` | Builds a small non-root image |
| `infra/main.tf` | All AWS resources (Terraform), in the order listed below |
| `deploy/appspec.yaml` | Tells CodeDeploy which container and port to shift traffic to |
| `.github/workflows/deploy.yml` | CI/CD: test, build, push, deploy |
| `scripts/load.sh` | Sends steady traffic so the alarm has data during the canary |

## AWS services and why

- **ECR**: stores images (immutable tags, scan on push).
- **ECS Fargate**: runs 2 containers, no servers to manage.
- **ALB with two target groups**: blue and green. CodeDeploy moves traffic between them.
- **CodeDeploy**: does the canary (`ECSCanary10Percent5Minutes`) and the rollback.
- **CloudWatch alarms + SNS**: detect 5xx errors, email us.
- **IAM + security groups**: containers accept traffic only from the ALB. Each service role has only the AWS managed policy it needs.

## Deploy it

Needs Terraform, AWS CLI (logged in), Docker.

```sh
cd infra
terraform init
# 1. create the registry first so we can push an image
terraform apply -target=aws_ecr_repository.app -var alert_email=you@example.com -var image=x
# 2. push the first image
aws ecr get-login-password --region ap-south-1 | docker login --username AWS --password-stdin <ecr_repository host>
docker build -t <ecr_repository>:v0 ../app && docker push <ecr_repository>:v0
# 3. create everything else (confirm the SNS email too)
terraform apply -var alert_email=you@example.com -var image=<ecr_repository>:v0
```

Then add GitHub repository secrets `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` (an IAM user that can push to ECR and use ECS and CodeDeploy). Merge to `main` to deploy.

## Demo for the evaluator

1. Open the `url` output in a browser: it shows the version.
2. Push a change to `main`: watch the canary in the CodeDeploy console (10%, then 100%).
3. Start load: `scripts/load.sh <url>`.
4. Actions tab -> deploy -> **Run workflow** -> tick `fault`. The new version returns 500s on the canary, the alarm fires within a few minutes, CodeDeploy rolls back, and the URL goes back to the old version. Show the deployment status, the alarm history and the email.

## Clean up

`terraform destroy -var alert_email=x -var image=x` (the ALB costs money while it exists).

## Known limits

- Plain HTTP: HTTPS needs a domain and a certificate.
- Tasks run in the default VPC with public IPs to avoid NAT gateway cost. Their security group still blocks everything except the ALB.
- Uses long-lived IAM access keys in GitHub secrets. Short-lived OIDC login would be safer.
- The alarm only protects a release while CodeDeploy is monitoring it, and it needs traffic.

# Demo and evaluation guide

Total time about 15 minutes. Do the **Before the demo** part earlier, because the first deploy and the alarm take a few minutes each.

## Where the marks are (70)

| Criterion | Marks | What the evaluator looks for | What we show |
|---|---:|---|---|
| Architecture | 8 | Diagram with AZs and data flow, Well-Architected, HA reasoning | README diagram, "Why these choices", 2 tasks over AZs, 2 target groups |
| AWS services | 12 | All listed services, working end to end | ECS, ECR, CodePipeline, CodeBuild, CodeDeploy, ALB, CloudWatch, SNS, all used in the demo |
| IaC | 10 | No console setup, parameterised, repeatable create and destroy | `terraform apply`, variables (`env`, `region`, `github_repo`), `terraform destroy` |
| CI/CD | 10 | Commit-triggered, test stage, versioned artifacts, rollback shown | Push starts the pipeline, tests in build, image tagged by commit, canary and rollback |
| Security | 8 | No keys, least privilege, secrets store, encryption, restricted SGs, scanning | Step 2 below |
| Monitoring | 7 | Logs, dashboard, alarms with notifications, failure and recovery | Steps 5 to 7 |
| Cost and hygiene | 3 | Estimate, tags, cleanup evidence | Pricing Calculator export, tag query, destroy and check |
| Docs and Git | 5 | README, meaningful commits, branching | Branch plus PR, commits from every member |
| Demo and viva | 7 | Live demo, trade-offs, individual answers | Everyone can explain their part, see the Q&A at the bottom |

### Things that would cost marks if we skip them

- **Commit history:** every team member should commit their own part. Work on a branch and merge by pull request. A single bulk commit is a "Needs Improvement".
- **Evidence:** take screenshots or a screen recording of the rollback, the alarm history and the notification email. The task sheet lists them as a deliverable. Put them in `evidence/`.
- **Pricing Calculator:** build the estimate on calculator.aws using the README table, export it, and put it in `evidence/`.
- **Cleanup:** run `terraform destroy` after the demo and keep a screenshot of the proof (step 9). Hard rule 6 in the sheet.
- **TLS (security, 8):** the rubric names encryption in transit. We use HTTP, so we can lose 1 or 2 marks there. If you want them back, add an HTTPS listener with an ACM certificate (a self-signed certificate imported into ACM works without a domain). Otherwise be ready to explain the trade-off.

## Before the demo

```sh
# 1. AWS login (no keys), then check you are in the right account
aws sso login
aws sts get-caller-identity

# 2. Create everything from code (about 5 minutes)
cd ~/work-sentinel/repo/infra
terraform init
terraform apply -var alert_email=YOUR_EMAIL -var github_branch=simple
```

Then do these once:
1. Confirm the subscription email from AWS SNS.
2. Console, CodePipeline, Settings, Connections: click **Update pending connection** (a GitHub owner of the repo must approve).
3. In the console, CodePipeline, open `sentinel-demo` and click **Release change** (or push a commit). Wait until all three stages are green. The placeholder is now replaced by our app.

```sh
# 3. Variables used in the demo
export URL=$(terraform output -raw url)
export ENV=demo
cd ..
curl $URL            # should say: hello from version <commit>
```

## Live demo script

### 1. Infrastructure as code (IaC, 10)

```sh
cd infra
ls *.tf                                   # split by concern
terraform state list | wc -l              # number of resources, all from code
terraform plan -var alert_email=x -var github_branch=simple | tail -3   # "No changes"
```

Say: the whole stack comes from these files. `var.env` lets us run a second copy (dev, demo) in the same account.

### 2. Security (8)

```sh
# No keys in the repo
git grep -iE 'AKIA|aws_secret|password' || echo "no hard-coded keys"

# Secret lives in Parameter Store, encrypted
aws ssm get-parameter --name /sentinel-demo/greeting --query 'Parameter.[Name,Type]'

# Tasks only accept traffic from the load balancer
aws ec2 describe-security-groups --filters Name=group-name,Values=sentinel-demo-task \
  --query 'SecurityGroups[].IpPermissions[].UserIdGroupPairs[].GroupId'

# Images are scanned on push
aws ecr describe-repositories --query 'repositories[].[repositoryName,imageScanningConfiguration.scanOnPush]'
aws ecr describe-image-scan-findings --repository-name sentinel-demo --image-id imageTag=$(git rev-parse --short=7 HEAD) \
  --query 'imageScanFindings.findingSeverityCounts'
```

Say: every service uses an IAM role, nothing has an access key. Each role only gets what it needs. The artifact bucket is encrypted and private.

### 3. Good release through the pipeline (CI/CD, 10)

```sh
git commit --allow-empty -m "release: healthy version"
git push

# Watch the pipeline (repeat a few times)
aws codepipeline get-pipeline-state --name sentinel-demo \
  --query 'stageStates[].[stageName,latestExecution.status]' --output table
```

Say: the push starts CodePipeline, CodeBuild runs go vet and go test inside the Docker build, pushes the image tagged with the commit, and writes the task definition. CodeDeploy then starts the canary.

In a second terminal show traffic moving from the old version to the new:

```sh
while true; do curl -s $URL; echo; sleep 1; done
```

```sh
# Deployment status and traffic shifting
ID=$(aws deploy list-deployments --application-name sentinel-demo --deployment-group-name sentinel-demo \
  --query 'deployments[0]' --output text)
aws deploy get-deployment --deployment-id $ID --query 'deploymentInfo.[status,deploymentConfigName]'
```

Say: 10% goes to the new version for 5 minutes, then 100%. Both target groups exist so rollback is just moving traffic back, with no rebuild.

### 4. Show monitoring (7)

```sh
aws cloudwatch describe-alarms --alarm-name-prefix sentinel-demo \
  --query 'MetricAlarms[].[AlarmName,StateValue,Threshold]' --output table
```

Open the CloudWatch dashboard `sentinel-demo` in the console.

### 5. Start load

The alarm needs traffic to measure. Keep this running in its own terminal.

```sh
scripts/load.sh $URL
```

### 6. Deploy the deliberately broken version

```sh
# Turn on the fault in the task definition and commit it
sed -i '' 's/\("FAULT", "value": \)"false"/\1"true"/' deploy/taskdef.json
git diff --stat
git commit -am "release: broken version (FAULT=true) for rollback demo"
git push
```

Say: this release passes its health check, so ECS thinks it is fine, but real requests return 500. Only a metric-based check can catch that, and that is why we use the alarm.

### 7. Show the automatic rollback (the main evidence)

After about 5 to 8 minutes (canary plus metric delay):

```sh
# The alarm
aws cloudwatch describe-alarm-history --alarm-name-prefix sentinel-demo --history-item-type StateUpdate \
  --max-items 4 --query 'AlarmHistoryItems[].[Timestamp,AlarmName,HistorySummary]' --output table

# The deployment was stopped by the alarm and rolled back
aws deploy get-deployment --deployment-id $(aws deploy list-deployments --application-name sentinel-demo \
  --deployment-group-name sentinel-demo --query 'deployments[1]' --output text) \
  --query 'deploymentInfo.[status,rollbackInfo.rollbackMessage]'

# Users are back on the good version
curl $URL
```

Show the emails (alarm, rollback, pipeline) and take screenshots of the CodeDeploy page, the alarm history and the email. Save them in `evidence/`.

Recover:

```sh
git revert HEAD --no-edit && git push
```

### 8. Documentation and Git (5)

```sh
git log --oneline --graph | head -15      # meaningful commits, branches
git shortlog -sn                          # every member contributed
```

### 9. Cleanup (cost and hygiene, 3)

Show tags first:

```sh
aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=sentinel-uc13 \
  --query 'length(ResourceTagMappingList)'
```

Stop the load script, then:

```sh
cd infra && terraform destroy -var alert_email=x -var github_branch=simple
```

Proof that everything is gone (screenshot this):

```sh
aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=sentinel-uc13 \
  --query 'length(ResourceTagMappingList)'          # expect 0
aws elbv2 describe-load-balancers --query 'LoadBalancers[].LoadBalancerName'
aws ecs list-clusters
aws ecr describe-repositories --query 'repositories[].repositoryName'
```

The CodeStar connection and SNS subscription can show as leftovers for a short while. Delete them in the console if they stay.

## Viva Q&A (likely questions)

- **Why blue/green and not rolling?** Two full environments exist, so rollback is a traffic switch (seconds) with no rebuild, and the old version keeps running until the new one is proven.
- **Why a canary?** Only 10% of users see a bad release before the alarm acts.
- **Why can the health check pass while the release is broken?** `/health` only proves the process is up. The 5xx alarm measures real requests, so it catches logic faults.
- **Why do you need load for the demo?** CloudWatch needs requests to count errors. With no traffic there is no data, so the alarm stays OK (`treat_missing_data = notBreaching`).
- **How does CodeDeploy know to roll back?** The alarms are attached to the deployment group. When one goes to ALARM during the deployment, CodeDeploy stops it and sends traffic back.
- **Why two target groups?** CodeDeploy needs one for the live version and one for the new version, and swaps their roles each release.
- **Why Fargate?** No servers to patch or size, and we pay per second.
- **Why are tasks in public subnets?** A NAT gateway costs about $35 a month. The task security group only allows the ALB, so they are still not reachable from the internet directly.
- **How is it highly available?** 2 tasks in different AZs behind a multi-AZ ALB. ECS replaces failed tasks.
- **Where is the secret kept?** SSM Parameter Store as a SecureString (KMS). The task execution role can read only that one parameter.
- **What would you add for production?** HTTPS with ACM and Route 53, an S3 remote state with locking, private subnets with VPC endpoints, autoscaling, a latency alarm and blocking image-scan results.
- **What does each person own?** Decide this now (for example: app and tests, Terraform, pipeline, monitoring and docs) and make sure each person's commits match it.

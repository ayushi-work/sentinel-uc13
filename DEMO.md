# Demo script (UC13: blue/green with alarm-based rollback)

Every command here was run against the real stack. About 25 minutes in total, because the canary waits 5 minutes on purpose. **Start Part 1 about 20 minutes before the evaluator arrives** so the slow parts are already done, then replay them in the console.

## What happens, in one sentence

`git push` starts CodePipeline, CodeBuild tests and builds an image into ECR, CodeDeploy sends 10% of traffic to the new version for 5 minutes, and if the CloudWatch 5xx alarm fires, CodeDeploy rolls back by itself and SNS emails us.

## Real timings from our test run

| Step | Time |
|---|---|
| Push to build finished | about 3 min |
| Canary (10% traffic) | 5 min |
| Pipeline fully green | about 13 min after the push |
| Broken release: first 500s seen | about 4 min after the push |
| Broken release: alarm fires, rollback done | about 7 min after the push |
| Alarm back to OK after rollback | about 10 min (or reset it, see Part 5) |

Evidence IDs from that run: good release `d-2BAQMGA7M`, broken release `d-M7CPJWA7M` (stopped by alarm), automatic rollback `d-HUG7T6B7M`.

## Setup (once per terminal)

```sh
export AWS_PROFILE=ayushi          # the profile for the account that holds the stack
export AWS_REGION=ap-south-1
aws sts get-caller-identity --query Account --output text   # must print 596294129701
cd ~/work-sentinel/repo
URL=http://$(aws elbv2 describe-load-balancers --names sentinel-simple --query 'LoadBalancers[0].DNSName' --output text)
curl $URL
```

Repeat the setup in every new terminal window (the `export` lines only last for that window).

`scripts/status.sh` prints the pipeline stages, the latest deployment, the alarms and the website's answer on one screen. Run it whenever you want to show progress.

## Part 1. Release a healthy version (start this early)

```sh
git commit --allow-empty -m "release: healthy version"
git push
scripts/status.sh
```

While it runs, in a second terminal show traffic moving from the old version to the new one:

```sh
while true; do curl -s $URL; echo; sleep 2; done
```

You will see mostly the old version and an occasional new one (the 10% canary). After 5 minutes it flips to 100% new.

Explain: CodeDeploy runs the new version in the **green** target group next to the live **blue** one, and the ALB splits traffic between them.

## Part 2. Infrastructure as code

```sh
ls infra/*.tf
terraform -chdir=infra state list | wc -l
```

Explain: nothing was created by hand. These files create the whole stack, `terraform destroy` removes it, and the `env` variable lets us run another copy side by side.

## Part 3. Architecture and high availability

```sh
aws ecs describe-tasks --cluster sentinel-simple \
  --tasks $(aws ecs list-tasks --cluster sentinel-simple --query taskArns --output text) \
  --query 'tasks[].[availabilityZone,lastStatus]' --output text
```

Output shows two tasks in two different AZs (`ap-south-1a` and `ap-south-1b`). Explain: if one data center fails, the other keeps serving, and the ALB's health check (`/health`) replaces dead tasks.

## Part 4. Security

```sh
git grep -iE 'AKIA|aws_secret|secret_access' || echo "no hard-coded keys"

aws ssm get-parameter --name /sentinel-simple/greeting --query 'Parameter.[Name,Type]' --output text

aws ec2 describe-security-groups --filters Name=group-name,Values=sentinel-simple-task \
  --query 'SecurityGroups[0].IpPermissions[0].[FromPort,UserIdGroupPairs[0].GroupId]' --output text
aws ec2 describe-security-groups --filters Name=group-name,Values=sentinel-simple-alb \
  --query 'SecurityGroups[0].GroupId' --output text

aws ecr describe-repositories --repository-names sentinel-simple \
  --query 'repositories[0].imageScanningConfiguration.scanOnPush' --output text

aws iam list-roles --query "Roles[?starts_with(RoleName,'sentinel-simple')].RoleName" --output text
```

Explain each line:
1. No access keys in the repo. Pipeline, build and deploy each use their own IAM role.
2. The greeting is an encrypted SecureString in Parameter Store, injected into the container.
3. The task security group allows port 8080 only from the load balancer's security group (the two IDs match).
4. Images are scanned on every push.
5. One IAM role per service, each with only what it needs.

## Part 5. Deploy a deliberately broken version

First make sure no old alarm is still active (a stopped canary leaves the alarm in ALARM for up to 10 minutes, and CodeDeploy refuses to start while an alarm is active):

```sh
scripts/status.sh                      # both alarms must say OK
# if one still says ALARM from an earlier run, reset it:
aws cloudwatch set-alarm-state --alarm-name sentinel-simple-green-5xx --state-value OK --state-reason "demo reset"
```

Start traffic, so the alarm has requests to count (keep this terminal open):

```sh
scripts/load.sh $URL
```

Turn on the fault, commit and push:

```sh
sed -i '' 's/\("FAULT", "value": \)"false"/\1"true"/' deploy/taskdef.json
git diff
git commit -am "release: broken version (FAULT=true)"
git push
```

Explain: the new version still passes its `/health` check, so ECS thinks it is fine, but real requests return 500. Only a metric on real traffic catches that, which is why the alarm exists.

Watch (repeat every minute or so):

```sh
scripts/status.sh
```

After about 4 minutes the load terminal starts printing some `500`s (the 10% canary). After about 7 minutes the alarm line changes to `ALARM` and the deployment is stopped and rolled back. The website goes back to the good version.

## Part 6. Proof of the rollback (take screenshots here)

```sh
aws deploy list-deployments --application-name sentinel-simple --deployment-group-name sentinel-simple --max-items 3
```

Newest first: the rollback deployment, then the broken one, then the good one. Use the broken one's ID:

```sh
aws deploy get-deployment --deployment-id <broken-id> \
  --query 'deploymentInfo.[status,errorInformation.message,rollbackInfo.rollbackMessage]' --output text

aws cloudwatch describe-alarm-history --alarm-name sentinel-simple-green-5xx \
  --history-item-type StateUpdate --max-items 3 --query 'AlarmHistoryItems[].[Timestamp,HistorySummary]' --output text

curl $URL
```

Expected: the broken deployment is `Stopped` with `ALARM_ACTIVE ... sentinel-simple-green-5xx`, with an automatic rollback ID; the alarm history shows `OK to ALARM`; and `curl` shows the healthy version.

Also show in the AWS console: CodeDeploy (the stopped deployment), CloudWatch (alarm and the `sentinel-simple` dashboard), CodePipeline (Deploy stage failed, as expected) and the notification emails. Stop the load script with Ctrl+C.

Put these screenshots in `evidence/`.

Restore the healthy version:

```sh
git revert HEAD --no-edit
git push
```

## Part 7. Git history

```sh
git log --oneline | head -10
git shortlog -sn
```

## Part 8. Clean up after the demo (required)

```sh
export TF_VAR_env=simple TF_VAR_alert_email=<your email> TF_VAR_github_branch=simple
export TF_VAR_connection_arn=<arn of the GitHub connection>
cd infra && terraform destroy
```

Proof that nothing is left (screenshot it):

```sh
aws elbv2 describe-load-balancers --query 'LoadBalancers[].LoadBalancerName'
aws ecs list-clusters --query clusterArns
aws ecr describe-repositories --query 'repositories[].repositoryName'
aws codepipeline list-pipelines --query 'pipelines[].name'
```

The GitHub connection is not created by our Terraform when `connection_arn` is set, so remove it in the console (CodePipeline, Settings, Connections) if it should go too.

## Viva answers

- **Why blue/green, not rolling?** Two full environments exist, so rollback is a traffic switch, with no rebuild, and the old version keeps running until the new one is proven.
- **Why a canary?** Only 10% of users see a bad release before the alarm acts.
- **Health check passed but the release is broken. Why?** `/health` only shows the process is up. The 5xx alarm measures real requests.
- **Why do you need load for the demo?** No requests means no metric data, so the alarm stays OK.
- **How does CodeDeploy know to roll back?** The two alarms are attached to the deployment group. If one goes to ALARM during a deployment, it stops and routes traffic back.
- **Why did the pipeline show "Failed" after a rollback?** The release did not complete, which is the correct result. The site stayed healthy.
- **Why public IPs on tasks?** A NAT gateway costs about $35 a month. The security group still only admits the load balancer.
- **Why HTTP only?** HTTPS needs a domain and certificate. We would add an ACM certificate and an HTTPS listener for production.
- **What would you add?** HTTPS, remote Terraform state in S3, private subnets, autoscaling, a latency alarm, scan results that block a release.

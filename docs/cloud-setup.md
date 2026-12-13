# Cloud setup

The dedicated demo stack is now provisioned in ap-south-1. ECS routes and secret-injected admin authentication pass live checks. The GitHub connection is now AVAILABLE. Source requests still report No Branch/No Commit for valid refs, so inspect the installation bound to the connection and its effective private repository read access. The remaining instructions are the reproducible setup procedure. Existing state and resources must be inspected before running setup again. Before running mutations, confirm the intended account/profile, spending budget, dedicated repository and demo branch, notification address, TLS certificate/domain or temporary restricted HTTP mode, and egress topology. Never paste credentials into chat. Use AWS SSO or another short-lived profile.

## 1. Inspect and approve bootstrap

```sh
export AWS_PROFILE=your-sso-profile AWS_REGION=ap-south-1
aws sso login --profile "$AWS_PROFILE"
aws sts get-caller-identity
cp infra/bootstrap/terraform.tfvars.example infra/bootstrap/terraform.tfvars
# Edit owner and globally unique state bucket name.
terraform -chdir=infra/bootstrap init
terraform -chdir=infra/bootstrap plan -out=bootstrap.tfplan
# After reviewing the account, pricing and plan, apply interactively.
terraform -chdir=infra/bootstrap apply bootstrap.tfplan
terraform -chdir=infra/bootstrap output
```

Bootstrap local state is sensitive. Store it securely, preserve backups, and do not commit it. The runtime backend is a different state key in the bootstrap bucket. Bootstrap itself may later migrate to a separate key, following Terraform's documented migrate-state workflow. Never destroy the state bucket while it is still in use by a managed stack.

The bootstrap creates encrypted ECR repositories, KMS, a versioned state bucket and secret metadata. It does not populate the admin token. Populate it from a protected file outside the repository after approval, and delete the file securely according to your platform workflow.

```sh
aws secretsmanager put-secret-value --secret-id YOUR_SECRET_ARN --secret-string file:///ABSOLUTE/PRIVATE/token-file
```

Do not use command-line plaintext tokens or enable shell tracing. Rotate with another secret version and restart/redeploy gateway tasks to inject it. The execution role can decrypt only the project key and read only the supplied secret ARN. The application task role has no AWS API permissions.

## 2. Prepare source and images

Use a dedicated GitHub repo and branch. The remote is https://github.com/ayushi-work/sentinel-uc13 and the source branch is demo. The repository is private. Authorize a GitHub CodeConnections installation through the account owner and copy its AVAILABLE connection ARN. The Terraform pipeline accepts an existing authorized connection so it never assumes permission to install an application on GitHub.

After installing the pinned scanners and starting a Docker engine, set repository URIs from bootstrap outputs and run the image bootstrap.

```sh
export GATEWAY_REPOSITORY=YOUR_GATEWAY_ECR_URI MOCK_REPOSITORY=YOUR_MOCK_ECR_URI
# install-scanners.sh targets isolated Linux CodeBuild, use matching local scanner installs on macOS.
bash scripts/bootstrap-images.sh
```

Use each returned digest in runtime inputs. Review the image scan before push. The mock has one shared image parameterized by SERVICE_NAME. Mock updates are outside the gateway pipeline.

## 3. Configure runtime and inspect the plan

```sh
cp infra/environments/demo/terraform.tfvars.example infra/environments/demo/terraform.tfvars
cp infra/environments/demo/backend.hcl.example infra/environments/demo/backend.hcl
# Fill real bootstrap outputs, image digests, source connection, account details and ingress.
terraform -chdir=infra/environments/demo init -reconfigure -backend-config=backend.hcl
terraform -chdir=infra/environments/demo plan -out=demo.tfplan
```

Choose an issued ACM certificate in the same region. Create an ALIAS/CNAME for your domain to the ALB after provisioning. Set domain_name to your certificate hostname. The `url` output uses that hostname for HTTPS and the ALB hostname for temporary HTTP mode. The alb_dns output is the DNS record target. With no domain, `http_only=true` creates a restricted HTTP listener and TLS remains an unmet criterion.

Before applying, check resource quantities against docs/cost.md and regional quotas. Budget and real account plan are pending. Apply only the reviewed plan after authorization. Resource creation can trigger pipeline execution and SNS confirmation email, so source release and notification consent must already be resolved.

```sh
terraform -chdir=infra/environments/demo apply demo.tfplan
terraform -chdir=infra/environments/demo output
```

Confirm the SNS email subscription and ECS stability. Confirm gateway and mock task images use the expected immutable digests. Inspect security groups, placement, target health and baseline alarms. Do not publish the faulty fixture until a complete stable pipeline release has succeeded.

## 4. Validate ownership and teardown

After each release, run `terraform plan` with the real backend and review for unexpected listener or task changes. CI validates configuration with a mocked provider, which does not establish account permissions, quotas, service acceptance or live deployment behavior.

After the final demo, stop load, stop triggers and wait for deployment completion. Back up state. Inventory dedicated versioned artifact/state bucket contents and ECR images. Repositories and buckets deliberately refuse forced deletion, so reviewed project data removal is required before destroy. Do not remove rollback images before the evaluation ends. Use `make destroy` for runtime after reviewing the destroy plan. Destroy bootstrap last only with explicit authorization, a state backup and an inventory of resources. Secrets and KMS keys have recovery/deletion waiting periods. Run verify-cleanup.sh, inspect project-tagged and untagged leftovers, and reconcile delayed billing. No teardown has been executed.

The gateway uses explicit task-set/target-health checks. Its Terraform rolling-service stability waiter is disabled because CODE_DEPLOY services report task sets instead of rolling deployments. Backend rolling-service waiters remain enabled. Cloud Map mock records rely on ECS task registration/deregistration, without custom service-discovery health probes.

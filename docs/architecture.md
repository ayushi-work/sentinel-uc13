# Architecture

```mermaid
flowchart LR
  Client --> ALB[ALB in two public subnets]
  ALB --> A[Physical target group A]
  ALB --> B[Physical target group B]
  A --> Gateway[ECS Fargate gateway in private subnets]
  B --> Gateway
  Gateway --> DNS[Cloud Map sentinel.local]
  DNS --> Users[Users mock]
  DNS --> Products[Products mock]
  DNS --> Orders[Orders mock]
  GitHub --> Pipeline[CodePipeline]
  Pipeline --> Build[CodeBuild tests and scans]
  Build --> ECR
  Build --> S3[Encrypted artifacts]
  S3 --> Deploy[CodeDeploy ECS canary]
  ECR --> Gateway
  Deploy --> ALB
  ALB --> CW[CloudWatch A and B alarms]
  CW --> Deploy
  CW --> SNS
  Deploy --> SNS
  Pipeline --> EventBridge --> SNS
```

The VPC defaults to 10.42.0.0/16. Public subnets are /24 indices 0 and 1, private subnets indices 10 and 11, distributed across two distinct AZs. Public subnets route through an internet gateway. Private tasks have no public addresses. Demo egress shares one NAT in AZ 1, HA egress provisions one per AZ, and endpoint mode provisions ECR API/DKR, Logs, Secrets Manager interfaces and an S3 gateway endpoint. Interface endpoints incur charges in both AZs. CodeBuild runs outside the VPC.

The ALB alone accepts approved client CIDRs. Only the ALB SG can contact gateway port 8080. Only the gateway SG can contact mock port 8080. Workloads can reach AWS HTTPS APIs and VPC DNS. There is no route from ALB directly to mocks. Backend count one is deliberately a demo availability compromise. ECS places Fargate tasks across available AZ capacity, and actual placement must be captured during cloud verification.

Both physical target groups persist. A/B roles swap on successful deployment. Both have their own target 5xx percentage and p95 alarms, attached to CodeDeploy. Health checks test the process, independently from backend correctness. A wrong private port therefore produces target-generated 502s while gateway tasks remain healthy.

Terraform owns bootstrap infrastructure. CodeDeploy owns the gateway service task definition, load-balancer attachment and production listener action after bootstrap. Those fields alone are ignored for drift. After every successful and failed deployment, run a real Terraform plan to verify it does not restore a stale release or listener action.

The design maps operational excellence to IaC and runbooks, reliability to canary recovery and health checks, security to private networking and IAM, performance efficiency to connection pooling and small tasks, cost optimization to short-lived environments, and sustainability to right-sizing and teardown. The canary and alarm recovery have live AWS evidence. Teardown remains pending until after evaluation.

In the deployed demo, the gateway is checked through the CodeDeploy PRIMARY task set and ALB target health. The Terraform rolling-service waiter is disabled for this CODE_DEPLOY gateway because AWS does not return rolling deployments for it. Backend service waiters remain enabled. Cloud Map custom health configuration is omitted to match the actual ECS-managed registration behavior and avoid unnecessary replacements.

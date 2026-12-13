# Cost worksheet

Existing account credits were checked before provisioning, and the user approved using those credits. Public Mumbai rates were retrieved from AWS Price List APIs and recorded in evidence/local/aws-price-rates.json. A complete AWS Pricing Calculator share/export remains pending. Credit balance changes with all account usage, and no spending cap is enforced by this project.

| Component | Demo inputs | HA comparison |
|---|---|---|
| Fargate baseline | 5 tasks, each 0.25 vCPU / 0.5 GiB, Linux x86_64 | 8 tasks with two per backend |
| Fargate deployment | Additional 2 gateway tasks through canary and termination wait | Same extra gateway tasks |
| ALB | One ALB, two AZs, runtime hours plus LCUs at measured traffic | Same ALB topology |
| Egress | One NAT gateway, hours and GB processed, cross-AZ traffic | Two NAT gateways, one per AZ |
| Endpoint alternative | Four interface services in two AZs plus S3 gateway, hours/data | Compare directly with NAT before choosing |
| Public IPv4 | NAT EIPs and public ALB IPv4 usage where charged | More NAT EIPs |
| ECR | Two repositories, image GB-month, scans | Retain tagged stable rollback images |
| Build and pipeline | CodeBuild minutes and CodePipeline V2 executions | Include failed and retried builds |
| Storage and telemetry | S3 versions, logs ingestion/storage, four alarms, dashboard, Container Insights and metrics | Retention default 7 days |
| Other | KMS key and API usage, Secrets Manager, SNS, domain/DNS if needed | Confirm regional prices |

For a planning scenario enter four hours of runtime, one stable deployment and one faulty deployment, 30 requests/s during a 20-minute demo, measured log volume and realistic build durations. These are editable assumptions, not measurements. Price baseline, overlapping deployment tasks, canary delay and troubleshooting time separately. Compare one NAT, two NATs and interface endpoints for ap-south-1. Add data transfer and public IP charges, without assuming free eligibility. Save the calculator share link/export, retrieval time, currency, total and assumptions under evidence/10-cost.

Resource tags include Project, Environment, Owner and ManagedBy. Budget alerts can be added after authorization but do not cap spending. Delete runtime after evaluation, keep state backups securely, and verify residual NAT gateways, EIPs, endpoints, repositories, buckets/versions, logs and scheduled key deletions. Billing can lag cleanup.

Use the [AWS Pricing Calculator](https://calculator.aws/) for the approved topology and date.

## Verified core cost scenario

The following USD rates were retrieved on 13 December 2026 for ap-south-1. Inputs are planning assumptions, with no free-tier deductions or tax treatment.

| Component | Unit rate | Four-hour scenario |
|---|---:|---:|
| Fargate Linux x86 vCPU-hour | $0.04256 | Included in five 0.25-vCPU tasks below |
| Fargate GB-hour | $0.004655 | Five 0.5-GiB tasks plus CPU total $0.25935 |
| Two extra gateway tasks for 20 minutes | Same task rates | $0.008645 |
| ALB-hour | $0.0239 | $0.0956 |
| ALB LCU-hour | $0.008 | $0.032 at one LCU for four hours |
| NAT gateway-hour | $0.056 | $0.224 |
| NAT processed GB | $0.056 | $0.056 at one GB |
| Public IPv4-hour | $0.005 | $0.06 assuming two ALB addresses and one NAT EIP |
| Core subtotal | | $0.735595 |

This subtotal excludes CodeBuild, CodePipeline, KMS, Secrets Manager, ECR, S3, CloudWatch, SNS, data transfer and any additional public addresses. It is not the full project cost. The baseline core infrastructure is roughly $4/day under these traffic assumptions if left running, plus the excluded services. Reconcile actual billing and credits after the demonstration. No claim of a zero-cost AWS deployment is made.

Rates and formulas can be checked against the recorded AWS Price List SKUs and the [Fargate pricing page](https://aws.amazon.com/fargate/pricing/), [VPC pricing page](https://aws.amazon.com/vpc/pricing/) and [ALB pricing page](https://aws.amazon.com/elasticloadbalancing/pricing/).

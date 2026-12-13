# Security decisions

Gateway and mocks run non-root with read-only runtime filesystems. Docker builders are digest-pinned and runtime images include CA roots. Only isolated CodeBuild enables Docker privileged mode. The application has no database or AWS SDK dependencies. No credentials have been supplied or committed.

The ALB accepts configured restricted CIDRs. Gateway and mock ingress reference separate SGs. Workload HTTPS egress is allowed for ECR, Logs and Secrets Manager, with DNS limited to the VPC range. A security review may further narrow HTTPS destinations using endpoint policies after verifying required service paths.

Secrets Manager stores the admin bearer token. Terraform creates metadata only, so secret values do not enter Terraform state or build artifacts. Fargate execution role reads the specific secret and project KMS key, pulls from the two ECR repositories and writes the application log group. The application task role has no policies. Refreshing an injected secret requires replacement tasks. The admin endpoint returns route names and version only and uses constant-time digest comparison. The gateway strips Authorization before forwarding to mocks.

Pipeline, build, deploy, execution and task roles are separate. ECR auth and ECS task registration have wildcard resources because those API actions require them. The AWS managed AWSCodeDeployRoleForECS baseline grants service integration permissions and requires a live IAM review. Other project actions use specific resources where supported. The deployment event publisher can publish only to the project SNS topic.

State and pipeline artifact S3 buckets block public access, require TLS, use versioning and customer-managed KMS encryption. ECR uses the project KMS key. CloudWatch Logs use service encryption at rest and seven-day retention. SNS currently uses service-managed storage protection without a configured customer-managed encryption key. External TLS uses ACM when supplied. ALB-to-task traffic is HTTP within the SG boundary. HTTP-only demo mode leaves external TLS evidence pending.

Trivy 0.77.0 is pinned by archive SHA-256 and govulncheck v1.11.0 is fetched through Go checksum verification. CI fails for reachable Go vulnerabilities or fixable HIGH/CRITICAL image findings. ECR asynchronous scanning supplements this synchronous gate. Scanner results are evidence only after actual execution. No image vulnerability result is claimed without a built image.

Incoming Forwarded and X-Forwarded-* values are replaced by ReverseProxy. The limiter is global per gateway process, without client-IP trust. Logging records route names, request IDs, statuses, duration, version and error category, and avoids tokens and query values. The gateway validates trusted startup upstreams and never accepts a destination URL from an HTTP request. Request bodies are limited to 1 MiB before forwarding. No automatic application-level retry is added for POST.

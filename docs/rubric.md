# Rubric traceability

| Criterion | Marks | Implemented files | Evidence still required |
|---|---:|---|---|
| Problem and architecture | 8 | architecture.md, network/security modules | Actual AZ/subnet diagram and placement |
| AWS services | 12 | compute, registry, pipeline, observability | Automatic recovery and complete pipeline evidence |
| IaC | 10 | Modular Terraform JSON, bootstrap, lockfiles, example backend | Post-release drift proof after CodeDeploy ownership changes |
| CI/CD | 10 | buildspec, ci-build, task template, CodeDeployToECS | Commit-triggered success, canary, rollback |
| Security | 8 | Roles/SGs, secret injection, pinned scanners | External TLS remains pending under the approved HTTP exception |
| Monitoring | 7 | Four A/B alarms, dashboard, SNS/EventBridge | Actual metrics, alarm history, received notifications |
| Cost/hygiene | 3 | cost worksheet, cleanup inspection script | Calculator export and actual cleanup |
| Documentation/version control | 5 | README, runbooks, Git history | Actual team contributions and repository review |
| Demo/viva | 7 | Fault fixture, k6, evidence scripts, viva notes | Live presentation and individual understanding |

Local tests establish application behavior. Terraform validation and a mock plan establish syntax, schemas and configuration logic. Neither establishes live AWS behavior or guarantees marks. Do not mark cloud evidence complete until source output is captured.

# Rubric traceability

| Criterion | Marks | Implemented files | Verified evidence or remaining work |
|---|---:|---|---|
| Problem and architecture | 8 | architecture.md, network/security modules | Actual two-AZ task placement recorded; presentation diagram can be added |
| AWS services | 12 | compute, registry, pipeline, observability | Complete live pipeline and automatic rollback recorded |
| IaC | 10 | Readable Terraform `.tf` modules, bootstrap, lockfiles, example backend | Real plans after success and rollback reported no drift |
| CI/CD | 10 | buildspec, ci-build, task template, CodeDeployToECS | Commit-triggered success, canary, fault and rollback verified |
| Security | 8 | Roles/SGs, secret injection, pinned scanners | External TLS remains pending under the approved HTTP exception |
| Monitoring | 7 | Four A/B alarms, dashboard, SNS/EventBridge | Actual metrics, alarm history and received notifications recorded |
| Cost/hygiene | 3 | cost worksheet, cleanup inspection script | Calculator export and actual cleanup |
| Documentation/version control | 5 | README, runbooks, Git history | Actual team contributions and repository review |
| Demo/viva | 7 | Fault fixture, k6, evidence scripts, viva notes | Live presentation and individual understanding |

Local tests establish application behavior. Real AWS pipeline, task set, alarm, notification and Terraform outputs establish the tested cloud behavior. Marks remain the evaluator's decision.

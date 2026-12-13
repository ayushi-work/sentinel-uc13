#!/usr/bin/env bash
set -euo pipefail
cat <<'TEXT'
Follow docs/runbook.md after an approved cloud plan and confirmed notifications.
1. Run BASE_URL=https://your-domain STABLE=true DURATION=2m k6 run tests/load.js.
2. Start continuous 20-minute load before a benign commit deployment.
3. Verify CodeDeploy Succeeded and all responses show that stable SHA.
4. On the isolated demo branch, copy tests/fixtures/fault-release.json to deploy/release.json.
5. Review, commit and push only when the fault release is authorized.
6. Observe the real target-group alarm and CodeDeploy automatic rollback.
7. Run scripts/smoke.sh and collect-evidence.sh. Revert the fault source commit.
This script does not publish commits or change traffic.
TEXT

#!/usr/bin/env bash
set -euo pipefail
: "${GATEWAY_REPOSITORY:?}" "${MOCK_REPOSITORY:?}"
sha=$(git rev-parse HEAD)
make lint test
govulncheck ./...
registry=${GATEWAY_REPOSITORY%/*}
aws ecr get-login-password | docker login --username AWS --password-stdin "$registry"
for kind in gateway mock; do
 if [[ "$kind" == gateway ]]; then uri=$GATEWAY_REPOSITORY; else uri=$MOCK_REPOSITORY; fi
 docker build --platform linux/amd64 -f "Dockerfile.$kind" --build-arg VERSION="$sha" -t "$uri:$sha" .
 trivy image --scanners vuln --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 "$uri:$sha"
 docker push "$uri:$sha"
 aws ecr describe-images --repository-name "${uri##*/}" --image-ids imageTag="$sha" --query 'imageDetails[0].imageDigest' --output text
done

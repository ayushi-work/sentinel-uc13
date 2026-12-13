#!/usr/bin/env bash
set -euo pipefail
export COMMIT_SHA=${CODEBUILD_RESOLVED_SOURCE_VERSION:?}
[[ "$COMMIT_SHA" =~ ^[a-f0-9]{40}$ ]] || { echo 'Expected full Git SHA'; exit 1; }
make lint test 2>&1 | tee test-summary.txt
govulncheck ./... 2>&1 | tee govulncheck.txt
registry=${GATEWAY_REPOSITORY%/*}
repo=${GATEWAY_REPOSITORY##*/}
# Immutable SHA retries fail clearly rather than trusting an unverified preexisting image.
if aws ecr describe-images --repository-name "$repo" --image-ids imageTag="$COMMIT_SHA" >/dev/null 2>&1; then
  echo 'SHA image already exists. Verify provenance and use a new reviewed commit for a retry.'; exit 1
fi
docker build --platform linux/amd64 -f Dockerfile.gateway --build-arg VERSION="$COMMIT_SHA" -t "$GATEWAY_REPOSITORY:$COMMIT_SHA" .
trivy image --scanners vuln --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 --format json --output trivy.json "$GATEWAY_REPOSITORY:$COMMIT_SHA"
aws ecr get-login-password | docker login --username AWS --password-stdin "$registry"
docker push "$GATEWAY_REPOSITORY:$COMMIT_SHA"
digest=$(aws ecr describe-images --repository-name "$repo" --image-ids imageTag="$COMMIT_SHA" --query 'imageDetails[0].imageDigest' --output text)
export IMAGE_DIGEST_URI="$GATEWAY_REPOSITORY@$digest"
python3 -c 'import json,os;open("imageDetail.json","w").write(json.dumps({"ImageURI":os.environ["IMAGE_DIGEST_URI"]}))'
python3 scripts/render-taskdef.py
cp deploy/appspec.yaml appspec.yaml
printf 'Built immutable image %s\n' "$IMAGE_DIGEST_URI"

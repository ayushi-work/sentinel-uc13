#!/usr/bin/env bash
set -euo pipefail
: "${PROJECT_PREFIX:?}" "${AWS_REGION:?}"
# Inspection only. These outputs need review and billing reconciliation.
aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=Sentinel --region "$AWS_REGION"
aws ec2 describe-nat-gateways --filter Name=state,Values=available,pending --region "$AWS_REGION"
aws ec2 describe-addresses --region "$AWS_REGION"
aws elbv2 describe-load-balancers --region "$AWS_REGION"
aws ecr describe-repositories --region "$AWS_REGION" --query "repositories[?starts_with(repositoryName, '$PROJECT_PREFIX')]"
aws kms list-aliases --region "$AWS_REGION" --query "Aliases[?starts_with(AliasName, 'alias/$PROJECT_PREFIX')]"
printf '%s\n' 'Inspect project resources only. Empty tag results do not prove all resources or delayed charges are gone.'

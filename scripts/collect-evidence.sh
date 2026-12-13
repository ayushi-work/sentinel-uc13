#!/usr/bin/env bash
set -euo pipefail
: "${CLUSTER:?}" "${LISTENER_ARN:?}" "${APPLICATION:?}" "${DEPLOYMENT_GROUP:?}"
dir="evidence/raw/$(date -u +%Y%m%dT%H%M%SZ)";mkdir -p "$dir";chmod 700 "$dir"
aws ecs describe-services --cluster "$CLUSTER" --services gateway users products orders >"$dir/services.json"
task_sets=$(aws ecs describe-services --cluster "$CLUSTER" --services gateway --query 'services[0].taskSets[].taskSetArn' --output text)
[[ -n "$task_sets" && "$task_sets" != None ]] || { echo 'Gateway task sets are missing'; exit 1; }
read -r -a task_set_arns <<< "$task_sets"
aws ecs describe-task-sets --cluster "$CLUSTER" --service gateway --task-sets "${task_set_arns[@]}" >"$dir/task-sets.json"
aws elbv2 describe-listeners --listener-arns "$LISTENER_ARN" >"$dir/listeners.json"
for arn in ${TARGET_GROUP_ARNS:?space-separated ARNs}; do aws elbv2 describe-target-health --target-group-arn "$arn" >"$dir/health-${arn##*/}.json";done
for alarm in ${ALARM_NAMES:?space-separated names}; do
 aws cloudwatch describe-alarms --alarm-names "$alarm" >"$dir/$alarm.json"
 aws cloudwatch describe-alarm-history --alarm-name "$alarm" --history-item-type StateUpdate >"$dir/$alarm-history.json"
done
aws deploy list-deployments --application-name "$APPLICATION" --deployment-group-name "$DEPLOYMENT_GROUP" >"$dir/deployments.json"
if [[ -n ${DEPLOYMENT_ID:-} ]];then aws deploy get-deployment --deployment-id "$DEPLOYMENT_ID" >"$dir/deployment.json";fi
if [[ -n ${PIPELINE_EXECUTION_ID:-} ]];then aws codepipeline get-pipeline-execution --pipeline-name "${PIPELINE:?}" --pipeline-execution-id "$PIPELINE_EXECUTION_ID" >"$dir/pipeline.json";fi
if [[ -n ${ECR_REPOSITORY:-} ]];then aws ecr describe-images --repository-name "$ECR_REPOSITORY" >"$dir/images.json";fi
if [[ -n ${LOG_GROUP:-} ]];then aws logs filter-log-events --log-group-name "$LOG_GROUP" --limit 100 >"$dir/logs.json";fi
printf 'Private raw evidence saved in %s. Redact identities, addresses and URLs before sharing.\n' "$dir"

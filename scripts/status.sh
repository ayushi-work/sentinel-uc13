#!/bin/sh
# One-screen status: pipeline stages, latest deployment, alarms, and what the website answers.
# Usage: scripts/status.sh        (set NAME=sentinel-<env> if you used another env)
NAME=${NAME:-sentinel-simple}
URL=http://$(aws elbv2 describe-load-balancers --names $NAME --query 'LoadBalancers[0].DNSName' --output text)

echo "== pipeline"
aws codepipeline get-pipeline-state --name $NAME --query 'stageStates[].[stageName,latestExecution.status]' --output text

echo "== deployment (latest)"
ID=$(aws deploy list-deployments --application-name $NAME --deployment-group-name $NAME --query 'deployments[0]' --output text)
aws deploy get-deployment --deployment-id $ID --query 'deploymentInfo.[deploymentId,status,rollbackInfo.rollbackMessage]' --output text

echo "== alarms"
aws cloudwatch describe-alarms --alarm-name-prefix $NAME --query 'MetricAlarms[].[AlarmName,StateValue]' --output text

echo "== website"
curl -s -m 3 $URL; echo

#!/bin/sh
# Usage: scripts/load.sh http://<alb-dns>
# Sends ~10 requests/second so the CloudWatch alarm has traffic to measure during a canary.
while true; do
  curl -s -o /dev/null -w "%{http_code}\n" "$1/"
  sleep 0.1
done

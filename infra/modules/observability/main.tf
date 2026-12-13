variable "prefix" {
  type = string
}

variable "region" {
  type = string
}

variable "notification_email" {
  type = string
}

variable "lb_suffix" {
  type = string
}

variable "cluster" {
  type = string
}

variable "target_groups" {
  type = map(object({ name = string, suffix = string, arn = string }))
}

variable "error_threshold" {
  type = number
}

variable "latency_threshold" {
  type = number
}

data "aws_caller_identity" "current" {
}

resource "aws_sns_topic" "alerts" {
  name = "${var.prefix}-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.notification_email
}

resource "aws_sns_topic_policy" "events" {
  arn = aws_sns_topic.alerts.arn
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Sid    = "AccountOwner",
        Effect = "Allow",
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        },
        Action = [
          "sns:GetTopicAttributes",
          "sns:SetTopicAttributes",
          "sns:AddPermission",
          "sns:RemovePermission",
          "sns:DeleteTopic",
          "sns:Subscribe",
          "sns:ListSubscriptionsByTopic",
          "sns:Publish"
        ],
        Resource = aws_sns_topic.alerts.arn
      },
      {
        Sid    = "AllowEventBridge",
        Effect = "Allow",
        Principal = {
          Service = "events.amazonaws.com"
        },
        Action   = "sns:Publish",
        Resource = aws_sns_topic.alerts.arn,
        Condition = {
          ArnEquals = {
            "aws:SourceArn" = aws_cloudwatch_event_rule.pipeline.arn
          }
        }
      },
      {
        Sid    = "AllowCloudWatch",
        Effect = "Allow",
        Principal = {
          Service = "cloudwatch.amazonaws.com"
        },
        Action   = "sns:Publish",
        Resource = aws_sns_topic.alerts.arn,
        Condition = {
          StringEquals = {
            "aws:SourceAccount" = data.aws_caller_identity.current.account_id
          }
        }
      }
    ]
  })
}

resource "aws_cloudwatch_metric_alarm" "errors" {
  for_each            = var.target_groups
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  datapoints_to_alarm = 2
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]
  alarm_name          = "${var.prefix}-${each.key}-error-rate"
  threshold           = var.error_threshold
  metric_query {
    id          = "rate"
    expression  = "IF(req>0,100*FILL(err,0)/req,0)"
    label       = "Target 5xx percent"
    return_data = true
  }
  metric_query {
    id          = "err"
    return_data = false
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_Target_5XX_Count"
      period      = 60
      stat        = "Sum"
      dimensions  = { LoadBalancer = var.lb_suffix, TargetGroup = each.value.suffix }
    }
  }
  metric_query {
    id          = "req"
    return_data = false
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "RequestCount"
      period      = 60
      stat        = "Sum"
      dimensions  = { LoadBalancer = var.lb_suffix, TargetGroup = each.value.suffix }
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "latency" {
  for_each                              = var.target_groups
  comparison_operator                   = "GreaterThanThreshold"
  evaluation_periods                    = 2
  datapoints_to_alarm                   = 2
  treat_missing_data                    = "notBreaching"
  alarm_actions                         = [aws_sns_topic.alerts.arn]
  ok_actions                            = [aws_sns_topic.alerts.arn]
  alarm_name                            = "${var.prefix}-${each.key}-p95"
  threshold                             = var.latency_threshold
  namespace                             = "AWS/ApplicationELB"
  metric_name                           = "TargetResponseTime"
  period                                = 60
  extended_statistic                    = "p95"
  evaluate_low_sample_count_percentiles = "evaluate"
  dimensions                            = { LoadBalancer = var.lb_suffix, TargetGroup = each.value.suffix }
}

resource "aws_cloudwatch_dashboard" "this" {
  dashboard_name = var.prefix
  dashboard_body = jsonencode({
    widgets = [
      {
        type   = "metric"
        x      = 0
        y      = 0
        width  = 12
        height = 6
        properties = {
          title  = "HTTPCode_Target_5XX_Count by physical target group"
          region = "${var.region}"
          period = 60
          stat   = "Sum"
          metrics = [
            [
              "AWS/ApplicationELB",
              "HTTPCode_Target_5XX_Count",
              "LoadBalancer",
              "${var.lb_suffix}",
              "TargetGroup",
              "${var.target_groups.a.suffix}",
            ],
            [
              "AWS/ApplicationELB",
              "HTTPCode_Target_5XX_Count",
              "LoadBalancer",
              "${var.lb_suffix}",
              "TargetGroup",
              "${var.target_groups.b.suffix}",
            ],
          ]
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 0
        width  = 12
        height = 6
        properties = {
          title  = "RequestCount by physical target group"
          region = "${var.region}"
          period = 60
          stat   = "Sum"
          metrics = [
            [
              "AWS/ApplicationELB",
              "RequestCount",
              "LoadBalancer",
              "${var.lb_suffix}",
              "TargetGroup",
              "${var.target_groups.a.suffix}",
            ],
            [
              "AWS/ApplicationELB",
              "RequestCount",
              "LoadBalancer",
              "${var.lb_suffix}",
              "TargetGroup",
              "${var.target_groups.b.suffix}",
            ],
          ]
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 6
        width  = 12
        height = 6
        properties = {
          title  = "TargetResponseTime by physical target group"
          region = "${var.region}"
          period = 60
          stat   = "p95"
          metrics = [
            [
              "AWS/ApplicationELB",
              "TargetResponseTime",
              "LoadBalancer",
              "${var.lb_suffix}",
              "TargetGroup",
              "${var.target_groups.a.suffix}",
            ],
            [
              "AWS/ApplicationELB",
              "TargetResponseTime",
              "LoadBalancer",
              "${var.lb_suffix}",
              "TargetGroup",
              "${var.target_groups.b.suffix}",
            ],
          ]
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 6
        width  = 12
        height = 6
        properties = {
          title  = "HealthyHostCount by physical target group"
          region = "${var.region}"
          period = 60
          stat   = "Minimum"
          metrics = [
            [
              "AWS/ApplicationELB",
              "HealthyHostCount",
              "LoadBalancer",
              "${var.lb_suffix}",
              "TargetGroup",
              "${var.target_groups.a.suffix}",
            ],
            [
              "AWS/ApplicationELB",
              "HealthyHostCount",
              "LoadBalancer",
              "${var.lb_suffix}",
              "TargetGroup",
              "${var.target_groups.b.suffix}",
            ],
          ]
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 12
        width  = 12
        height = 6
        properties = {
          title  = "Gateway utilization"
          region = "${var.region}"
          period = 60
          metrics = [
            ["AWS/ECS", "CPUUtilization", "ClusterName", "${var.cluster}", "ServiceName", "gateway"],
            ["AWS/ECS", "MemoryUtilization", "ClusterName", "${var.cluster}", "ServiceName", "gateway"],
          ]
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 12
        width  = 12
        height = 6
        properties = {
          title  = "ALB total error rate and latency"
          region = "${var.region}"
          period = 60
          metrics = [
            [
              {
                expression = "IF(req>0,100*FILL(err,0)/req,0)"
                id         = "rate"
                label      = "5xx %"
              },
            ],
            [
              "AWS/ApplicationELB",
              "RequestCount",
              "LoadBalancer",
              "${var.lb_suffix}",
              {
                id      = "req"
                stat    = "Sum"
                visible = false
              },
            ],
            [
              "AWS/ApplicationELB",
              "HTTPCode_Target_5XX_Count",
              "LoadBalancer",
              "${var.lb_suffix}",
              {
                id      = "err"
                stat    = "Sum"
                visible = false
              },
            ],
            [
              "AWS/ApplicationELB",
              "TargetResponseTime",
              "LoadBalancer",
              "${var.lb_suffix}",
              {
                stat  = "p95"
                yAxis = "right"
              },
            ],
          ]
        }
      },
    ]
  })
}

resource "aws_cloudwatch_event_rule" "pipeline" {
  name = "${var.prefix}-pipeline-failed"
  event_pattern = jsonencode({
    source = [
      "aws.codepipeline"
    ],
    "detail-type" = [
      "CodePipeline Pipeline Execution State Change"
    ],
    detail = {
      pipeline = [
        var.prefix
      ],
      state = [
        "FAILED"
      ]
    }
  })
}

resource "aws_cloudwatch_event_target" "sns" {
  rule = aws_cloudwatch_event_rule.pipeline.name
  arn  = aws_sns_topic.alerts.arn
}

output "alarm_names" {
  value = concat([for a in aws_cloudwatch_metric_alarm.errors : a.alarm_name], [for a in aws_cloudwatch_metric_alarm.latency : a.alarm_name])
}

output "sns_arn" {
  value = aws_sns_topic.alerts.arn
}

output "dashboard" {
  value = aws_cloudwatch_dashboard.this.dashboard_name
}

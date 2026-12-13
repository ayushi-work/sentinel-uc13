variable "prefix" {
  type = string
}

variable "region" {
  type = string
}

variable "kms_key_arn" {
  type = string
}

variable "connection_arn" {
  type = string
}

variable "repository" {
  type = string
}

variable "branch" {
  type = string
}

variable "gateway_ecr_uri" {
  type = string
}

variable "gateway_ecr_arn" {
  type = string
}

variable "execution_role_arn" {
  type = string
}

variable "task_role_arn" {
  type = string
}

variable "admin_secret_arn" {
  type = string
}

variable "log_group" {
  type = string
}

variable "cluster" {
  type = string
}

variable "listener_arn" {
  type = string
}

variable "sns_arn" {
  type = string
}

variable "task_cpu" {
  type = string
}

variable "task_memory" {
  type = string
}

variable "alarm_names" {
  type = list(string)
}

variable "target_groups" {
  type = map(object({ name = string, suffix = string, arn = string }))
}

data "aws_caller_identity" "current" {
}

resource "aws_s3_bucket" "artifacts" {
  bucket_prefix = "${var.prefix}-artifacts-"
  force_destroy = false
}

resource "aws_s3_bucket_versioning" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = var.kms_key_arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "artifacts" {
  bucket                  = aws_s3_bucket.artifacts.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect    = "Deny",
        Principal = "*",
        Action    = "s3:*",
        Resource = [
          aws_s3_bucket.artifacts.arn,
          "${aws_s3_bucket.artifacts.arn}/*"
        ],
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      }
    ]
  })
}

resource "aws_iam_role" "pipeline" {
  name = "${var.prefix}-pipeline"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "codepipeline.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      },
    ]
  })
}

resource "aws_iam_role" "build" {
  name = "${var.prefix}-build"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "codebuild.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      },
    ]
  })
}

resource "aws_iam_role" "deploy" {
  name = "${var.prefix}-deploy"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "codedeploy.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      },
    ]
  })
}

resource "aws_iam_role_policy_attachment" "deploy" {
  role       = aws_iam_role.deploy.name
  policy_arn = "arn:aws:iam::aws:policy/AWSCodeDeployRoleForECS"
}

resource "aws_iam_role_policy" "pipeline" {
  role = aws_iam_role.pipeline.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:GetObjectVersion", "s3:PutObject"]
        Resource = ["${aws_s3_bucket.artifacts.arn}/*"]
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetBucketVersioning", "s3:GetBucketLocation", "s3:ListBucket"]
        Resource = ["${aws_s3_bucket.artifacts.arn}"]
      },
      {
        Effect   = "Allow"
        Action   = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey", "kms:DescribeKey"]
        Resource = ["${var.kms_key_arn}"]
      },
      {
        Effect   = "Allow"
        Action   = ["codeconnections:UseConnection", "codestar-connections:UseConnection"]
        Resource = ["${var.connection_arn}"]
      },
      {
        Effect   = "Allow"
        Action   = ["codebuild:StartBuild", "codebuild:BatchGetBuilds"]
        Resource = ["${aws_codebuild_project.gateway.arn}"]
      },
      {
        Effect = "Allow"
        Action = [
          "codedeploy:CreateDeployment",
          "codedeploy:GetDeployment",
          "codedeploy:GetApplication",
          "codedeploy:GetApplicationRevision",
          "codedeploy:RegisterApplicationRevision",
          "codedeploy:GetDeploymentGroup",
        ]
        Resource = [
          "${aws_codedeploy_app.gateway.arn}",
          "${aws_codedeploy_deployment_group.gateway.arn}",
        ]
      },
      {
        Effect = "Allow"
        Action = ["codedeploy:GetDeploymentConfig"]
        Resource = [
          "arn:aws:codedeploy:${var.region}:${data.aws_caller_identity.current.account_id}:deploymentconfig:CodeDeployDefault.ECSCanary10Percent5Minutes",
        ]
      },
      {
        Effect   = "Allow"
        Action   = ["ecs:RegisterTaskDefinition"]
        Resource = ["*"]
      },
      {
        Effect = "Allow"
        Action = ["ecs:DescribeTaskDefinition"]
        Resource = [
          "arn:aws:ecs:${var.region}:${data.aws_caller_identity.current.account_id}:task-definition/${var.prefix}-gateway:*",
        ]
      },
      {
        Effect   = "Allow"
        Action   = ["iam:PassRole"]
        Resource = ["${var.execution_role_arn}", "${var.task_role_arn}"]
        Condition = {
          StringEquals = {
            "iam:PassedToService" = ["ecs.amazonaws.com", "ecs-tasks.amazonaws.com"]
          }
        }
      },
    ]
  })
}

resource "aws_iam_role_policy" "build" {
  role = aws_iam_role.build.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:GetObjectVersion", "s3:PutObject"]
        Resource = ["${aws_s3_bucket.artifacts.arn}/*"]
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetBucketVersioning", "s3:GetBucketLocation"]
        Resource = ["${aws_s3_bucket.artifacts.arn}"]
      },
      {
        Effect   = "Allow"
        Action   = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey", "kms:DescribeKey"]
        Resource = ["${var.kms_key_arn}"]
      },
      {
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = ["*"]
      },
      {
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:InitiateLayerUpload",
          "ecr:UploadLayerPart",
          "ecr:CompleteLayerUpload",
          "ecr:PutImage",
          "ecr:DescribeImages",
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer",
        ]
        Resource = ["${var.gateway_ecr_arn}"]
      },
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = ["${aws_cloudwatch_log_group.build.arn}:*"]
      },
    ]
  })
}

resource "aws_iam_role_policy" "deploy_sns" {
  role   = aws_iam_role.deploy.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Action = ["sns:Publish"], Resource = var.sns_arn }] })
}

resource "aws_cloudwatch_log_group" "build" {
  name              = "/codebuild/${var.prefix}"
  retention_in_days = 7
}

resource "aws_codedeploy_app" "gateway" {
  name             = var.prefix
  compute_platform = "ECS"
}

resource "aws_codedeploy_deployment_group" "gateway" {
  app_name               = aws_codedeploy_app.gateway.name
  deployment_group_name  = var.prefix
  service_role_arn       = aws_iam_role.deploy.arn
  deployment_config_name = "CodeDeployDefault.ECSCanary10Percent5Minutes"
  deployment_style {
    deployment_type   = "BLUE_GREEN"
    deployment_option = "WITH_TRAFFIC_CONTROL"
  }
  blue_green_deployment_config {
    deployment_ready_option {
      action_on_timeout = "CONTINUE_DEPLOYMENT"
    }
    terminate_blue_instances_on_deployment_success {
      action                           = "TERMINATE"
      termination_wait_time_in_minutes = 5
    }
  }
  ecs_service {
    cluster_name = var.cluster
    service_name = "gateway"
  }
  load_balancer_info {
    target_group_pair_info {
      prod_traffic_route {
        listener_arns = [var.listener_arn]
      }
      target_group {
        name = var.target_groups.a.name
      }
      target_group {
        name = var.target_groups.b.name
      }
    }
  }
  alarm_configuration {
    enabled                   = true
    ignore_poll_alarm_failure = false
    alarms                    = var.alarm_names
  }
  auto_rollback_configuration {
    enabled = true
    events  = ["DEPLOYMENT_FAILURE", "DEPLOYMENT_STOP_ON_ALARM"]
  }
  trigger_configuration {
    trigger_name       = "deployment-events"
    trigger_target_arn = var.sns_arn
    trigger_events     = ["DeploymentSuccess", "DeploymentFailure", "DeploymentRollback"]
  }
  depends_on = [aws_iam_role_policy_attachment.deploy, aws_iam_role_policy.deploy_sns]
}

resource "aws_codebuild_project" "gateway" {
  name           = var.prefix
  service_role   = aws_iam_role.build.arn
  build_timeout  = 30
  encryption_key = var.kms_key_arn
  artifacts {
    type = "CODEPIPELINE"
  }
  source {
    type      = "CODEPIPELINE"
    buildspec = "deploy/buildspec.yml"
  }
  environment {
    compute_type    = "BUILD_GENERAL1_SMALL"
    image           = "aws/codebuild/standard:8.0"
    type            = "LINUX_CONTAINER"
    privileged_mode = true
    environment_variable {
      name  = "GATEWAY_REPOSITORY"
      value = var.gateway_ecr_uri
    }
    environment_variable {
      name  = "EXECUTION_ROLE_ARN"
      value = var.execution_role_arn
    }
    environment_variable {
      name  = "TASK_ROLE_ARN"
      value = var.task_role_arn
    }
    environment_variable {
      name  = "ADMIN_SECRET_ARN"
      value = var.admin_secret_arn
    }
    environment_variable {
      name  = "LOG_GROUP"
      value = var.log_group
    }
    environment_variable {
      name  = "FAMILY"
      value = "${var.prefix}-gateway"
    }
    environment_variable {
      name  = "TASK_CPU"
      value = var.task_cpu
    }
    environment_variable {
      name  = "TASK_MEMORY"
      value = var.task_memory
    }
    environment_variable {
      name  = "AWS_REGION"
      value = var.region
    }
  }
  logs_config {
    cloudwatch_logs {
      group_name = aws_cloudwatch_log_group.build.name
      status     = "ENABLED"
    }
  }
}

resource "aws_codepipeline" "gateway" {
  name           = var.prefix
  role_arn       = aws_iam_role.pipeline.arn
  pipeline_type  = "V2"
  execution_mode = "QUEUED"
  artifact_store {
    location = aws_s3_bucket.artifacts.bucket
    type     = "S3"
    encryption_key {
      id   = var.kms_key_arn
      type = "KMS"
    }
  }
  stage {
    name = "Source"
    action {
      name             = "GitHub"
      category         = "Source"
      owner            = "AWS"
      provider         = "CodeStarSourceConnection"
      version          = "1"
      output_artifacts = ["SourceArtifact"]
      configuration    = { ConnectionArn = var.connection_arn, FullRepositoryId = var.repository, BranchName = var.branch, DetectChanges = "false" }
    }
  }
  stage {
    name = "Build"
    action {
      name             = "TestScanBuild"
      category         = "Build"
      owner            = "AWS"
      provider         = "CodeBuild"
      version          = "1"
      input_artifacts  = ["SourceArtifact"]
      output_artifacts = ["BuildArtifact"]
      configuration    = { ProjectName = aws_codebuild_project.gateway.name }
    }
  }
  stage {
    name = "Deploy"
    action {
      name            = "BlueGreen"
      category        = "Deploy"
      owner           = "AWS"
      provider        = "CodeDeployToECS"
      version         = "1"
      input_artifacts = ["BuildArtifact"]
      configuration = {
        ApplicationName                = aws_codedeploy_app.gateway.name,
        DeploymentGroupName            = aws_codedeploy_deployment_group.gateway.deployment_group_name,
        TaskDefinitionTemplateArtifact = "BuildArtifact",
        TaskDefinitionTemplatePath     = "taskdef.json",
        AppSpecTemplateArtifact        = "BuildArtifact",
        AppSpecTemplatePath            = "appspec.yaml",
        Image1ArtifactName             = "BuildArtifact",
        Image1ContainerName            = "IMAGE1_NAME"
      }
    }
  }
  depends_on = [aws_iam_role_policy.pipeline, aws_iam_role_policy.build]
  trigger {
    provider_type = "CodeStarSourceConnection"
    git_configuration {
      source_action_name = "GitHub"
      push {
        branches {
          includes = [var.branch]
        }
      }
    }
  }
}

output "pipeline" {
  value = aws_codepipeline.gateway.name
}

output "application" {
  value = aws_codedeploy_app.gateway.name
}

output "deployment_group" {
  value = aws_codedeploy_deployment_group.gateway.deployment_group_name
}

output "artifact_bucket" {
  value = aws_s3_bucket.artifacts.bucket
}

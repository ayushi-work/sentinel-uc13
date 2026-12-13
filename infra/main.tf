terraform {
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
}

variable "region" {
  default = "ap-south-1"
}

variable "env" {
  description = "Name suffix, so several copies (dev, demo) can live in one account"
  default     = "demo"
}

variable "alert_email" {
  description = "Gets an email on alarms, rollbacks and pipeline failures"
  type        = string
}

variable "github_repo" {
  description = "owner/name of the GitHub repository"
  default     = "ayushi-work/sentinel-uc13"
}

variable "github_branch" {
  default = "main"
}

variable "connection_arn" {
  description = "Existing, already authorised GitHub connection. Leave empty to create a new one (needs a manual click)."
  default     = ""
}

variable "greeting" {
  description = "Stored in SSM Parameter Store (encrypted), read by the app at start"
  type        = string
  sensitive   = true
  default     = "hello"
}

provider "aws" {
  region = var.region

  default_tags {
    tags = { Project = "sentinel-uc13", Env = var.env }
  }
}

data "aws_caller_identity" "me" {}

locals {
  name = "sentinel-${var.env}"
}

output "url" {
  value = "http://${aws_lb.main.dns_name}"
}

output "ecr_repository" {
  value = aws_ecr_repository.app.repository_url
}

output "github_connection" {
  value = var.connection_arn != "" ? "using existing connection" : "Open CodePipeline > Settings > Connections and click 'Update pending connection' once: ${aws_codestarconnections_connection.github[0].arn}"
}

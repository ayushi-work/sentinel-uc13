terraform {
  required_version = "= 1.16.1"
  required_providers {
    aws = { source = "hashicorp/aws", version = "= 6.75.0" }
  }
}

variable "region" {
  type    = string
  default = "ap-south-1"
}

variable "prefix" {
  type    = string
  default = "sentinel-demo"
}

variable "state_bucket" {
  type = string
}

variable "owner" {
  type = string
}

provider "aws" {
  region = var.region
  default_tags {
    tags = { Project = "Sentinel", Environment = "demo", Owner = var.owner, ManagedBy = "Terraform" }
  }
}

resource "aws_s3_bucket" "state" {
  bucket        = var.state_bucket
  force_destroy = false
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.project.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "state" {
  bucket = aws_s3_bucket.state.id
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect    = "Deny",
        Principal = "*",
        Action    = "s3:*",
        Resource = [
          aws_s3_bucket.state.arn,
          "${aws_s3_bucket.state.arn}/*"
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

resource "aws_kms_key" "project" {
  description             = "Sentinel project encryption"
  enable_key_rotation     = true
  deletion_window_in_days = 7
}

resource "aws_kms_alias" "project" {
  name          = "alias/${var.prefix}"
  target_key_id = aws_kms_key.project.key_id
}

resource "aws_secretsmanager_secret" "admin" {
  name                    = "${var.prefix}/admin-token"
  kms_key_id              = aws_kms_key.project.arn
  recovery_window_in_days = 7
}

resource "aws_codeconnections_connection" "github" {
  name          = "${var.prefix}-github"
  provider_type = "GitHub"
}

module "registry" {
  source      = "../modules/registry"
  prefix      = var.prefix
  kms_key_arn = aws_kms_key.project.arn
}

output "state_bucket" {
  value = aws_s3_bucket.state.id
}

output "kms_key_arn" {
  value = aws_kms_key.project.arn
}

output "ecr_uris" {
  value = module.registry.uris
}

output "ecr_arns" {
  value = module.registry.arns
}

output "admin_secret_arn" {
  value = aws_secretsmanager_secret.admin.arn
}

output "connection_arn" {
  value = aws_codeconnections_connection.github.arn
}

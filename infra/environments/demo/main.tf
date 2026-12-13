terraform {
  required_version = "= 1.16.1"
  required_providers {
    aws = { source = "hashicorp/aws", version = "= 6.75.0" }
  }
  backend "s3" {
  }
}

variable "region" {
  type    = string
  default = "ap-south-1"
}

variable "prefix" {
  type    = string
  default = "sentinel-demo"
  validation {
    condition     = length(var.prefix) <= 24
    error_message = "Prefix must be 24 characters or fewer."
  }
}

variable "environment" {
  type    = string
  default = "demo"
}

variable "owner" {
  type = string
}

variable "vpc_cidr" {
  type    = string
  default = "10.42.0.0/16"
}

variable "azs" {
  type    = list(string)
  default = ["ap-south-1a", "ap-south-1b"]
  validation {
    condition     = length(var.azs) == 2 && length(distinct(var.azs)) == 2
    error_message = "Exactly two distinct AZs required."
  }
}

variable "egress_mode" {
  type    = string
  default = "demo"
}

variable "gateway_count" {
  type    = number
  default = 2
}

variable "backend_count" {
  type    = number
  default = 1
}

variable "task_cpu" {
  type    = string
  default = "256"
}

variable "task_memory" {
  type    = string
  default = "512"
}

variable "log_retention" {
  type    = number
  default = 7
}

variable "http_only" {
  type    = bool
  default = false
}

variable "certificate_arn" {
  type    = string
  default = ""
  validation {
    condition     = var.http_only || var.certificate_arn != ""
    error_message = "Supply certificate_arn or explicitly choose temporary http_only mode."
  }
}

variable "ingress_cidrs" {
  type = list(string)
  validation {
    condition     = length(var.ingress_cidrs) > 0 && !contains(var.ingress_cidrs, "0.0.0.0/0")
    error_message = "Provide restricted ingress CIDRs."
  }
}

variable "error_threshold" {
  type    = number
  default = 5
}

variable "latency_threshold" {
  type    = number
  default = 1
}

variable "branch" {
  type    = string
  default = "demo"
}

variable "gateway_image" {
  type = string
}

variable "mock_image" {
  type = string
}

variable "initial_version" {
  type = string
}

variable "kms_key_arn" {
  type = string
}

variable "admin_secret_arn" {
  type = string
}

variable "connection_arn" {
  type = string
}

variable "repository" {
  type = string
}

variable "notification_email" {
  type = string
}

variable "ecr_uris" {
  type = map(string)
}

variable "ecr_arns" {
  type = map(string)
}

variable "domain_name" {
  type    = string
  default = ""
  validation {
    condition     = var.http_only || var.domain_name != ""
    error_message = "Supply the certificate hostname in domain_name for HTTPS."
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = { Project = "Sentinel", Environment = var.environment, Owner = var.owner, ManagedBy = "Terraform" }
  }
}

module "network" {
  source      = "../../modules/network"
  prefix      = var.prefix
  region      = var.region
  cidr        = var.vpc_cidr
  azs         = var.azs
  egress_mode = var.egress_mode
}

module "security" {
  source        = "../../modules/security"
  prefix        = var.prefix
  vpc_id        = module.network.vpc_id
  vpc_cidr      = var.vpc_cidr
  ingress_cidrs = var.ingress_cidrs
}

module "compute" {
  source           = "../../modules/compute"
  prefix           = var.prefix
  region           = var.region
  gateway_image    = var.gateway_image
  mock_image       = var.mock_image
  initial_version  = var.initial_version
  admin_secret_arn = var.admin_secret_arn
  kms_key_arn      = var.kms_key_arn
  certificate_arn  = var.certificate_arn
  http_only        = var.http_only
  gateway_count    = var.gateway_count
  backend_count    = var.backend_count
  task_cpu         = var.task_cpu
  task_memory      = var.task_memory
  log_retention    = var.log_retention
  vpc_id           = module.network.vpc_id
  public_subnets   = module.network.public_subnets
  private_subnets  = module.network.private_subnets
  alb_sg           = module.security.alb
  gateway_sg       = module.security.gateway
  backend_sg       = module.security.backend
  ecr_arns         = values(var.ecr_arns)
}

module "observability" {
  source             = "../../modules/observability"
  prefix             = var.prefix
  region             = var.region
  notification_email = var.notification_email
  error_threshold    = var.error_threshold
  latency_threshold  = var.latency_threshold
  target_groups      = module.compute.target_groups
  cluster            = module.compute.cluster
  lb_suffix          = module.compute.lb_suffix
}

module "pipeline" {
  source             = "../../modules/pipeline"
  prefix             = var.prefix
  region             = var.region
  kms_key_arn        = var.kms_key_arn
  connection_arn     = var.connection_arn
  repository         = var.repository
  branch             = var.branch
  admin_secret_arn   = var.admin_secret_arn
  task_cpu           = var.task_cpu
  task_memory        = var.task_memory
  execution_role_arn = module.compute.execution_role_arn
  task_role_arn      = module.compute.task_role_arn
  log_group          = module.compute.log_group
  cluster            = module.compute.cluster
  listener_arn       = module.compute.listener_arn
  target_groups      = module.compute.target_groups
  sns_arn            = module.observability.sns_arn
  alarm_names        = module.observability.alarm_names
  gateway_ecr_uri    = var.ecr_uris.gateway
  gateway_ecr_arn    = var.ecr_arns.gateway
  depends_on         = [module.compute]
}

output "url" {
  value = "${var.http_only ? "http" : "https"}://${var.http_only ? module.compute.lb_dns : var.domain_name}"
}

output "alb_dns" {
  value = module.compute.lb_dns
}

output "cluster" {
  value = module.compute.cluster
}

output "service" {
  value = module.compute.service
}

output "listener_arn" {
  value = module.compute.listener_arn
}

output "target_groups" {
  value = module.compute.target_groups
}

output "pipeline" {
  value = module.pipeline.pipeline
}

output "application" {
  value = module.pipeline.application
}

output "deployment_group" {
  value = module.pipeline.deployment_group
}

output "alarm_names" {
  value = module.observability.alarm_names
}

output "sns_arn" {
  value = module.observability.sns_arn
}

output "dashboard" {
  value = module.observability.dashboard
}

output "artifact_bucket" {
  value = module.pipeline.artifact_bucket
}

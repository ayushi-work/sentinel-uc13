variable "prefix" {
  type = string
}

variable "region" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "alb_sg" {
  type = string
}

variable "gateway_sg" {
  type = string
}

variable "backend_sg" {
  type = string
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

variable "admin_secret_arn" {
  type = string
}

variable "kms_key_arn" {
  type = string
}

variable "certificate_arn" {
  type = string
}

variable "task_cpu" {
  type = string
}

variable "task_memory" {
  type = string
}

variable "public_subnets" {
  type = list(string)
}

variable "private_subnets" {
  type = list(string)
}

variable "ecr_arns" {
  type = list(string)
}

variable "gateway_count" {
  type = number
}

variable "backend_count" {
  type = number
}

variable "log_retention" {
  type = number
}

variable "http_only" {
  type = bool
}

locals {
  gateway_task = templatefile("${path.module}/../../../deploy/taskdef.template.json", {
    FAMILY             = "${var.prefix}-gateway",
    TASK_CPU           = "${var.task_cpu}",
    TASK_MEMORY        = "${var.task_memory}",
    EXECUTION_ROLE_ARN = "${aws_iam_role.execution.arn}",
    TASK_ROLE_ARN      = "${aws_iam_role.task.arn}",
    IMAGE_URI          = "${var.gateway_image}",
    COMMIT_SHA         = "${var.initial_version}",
    ADMIN_SECRET_ARN   = "${var.admin_secret_arn}",
    LOG_GROUP          = "${aws_cloudwatch_log_group.app.name}",
    AWS_REGION         = "${var.region}",
    USERS_UPSTREAMS    = "http://users.sentinel.local:8080",
    PRODUCTS_UPSTREAMS = "http://products.sentinel.local:8080",
    ORDERS_UPSTREAMS   = "http://orders.sentinel.local:8080"
  })
}

resource "aws_ecs_cluster" "this" {
  name = var.prefix
  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}

resource "aws_cloudwatch_log_group" "app" {
  name              = "/ecs/${var.prefix}"
  retention_in_days = var.log_retention
}

resource "aws_iam_role" "execution" {
  name = "${var.prefix}-execution"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      },
    ]
  })
}

resource "aws_iam_role" "task" {
  name = "${var.prefix}-task"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      },
    ]
  })
}

resource "aws_iam_role_policy" "execution" {
  role = aws_iam_role.execution.id
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Action = [
          "ecr:GetAuthorizationToken"
        ],
        Resource = "*"
      },
      {
        Effect = "Allow",
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage"
        ],
        Resource = var.ecr_arns
      },
      {
        Effect = "Allow",
        Action = [
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ],
        Resource = "${aws_cloudwatch_log_group.app.arn}:*"
      },
      {
        Effect = "Allow",
        Action = [
          "secretsmanager:GetSecretValue"
        ],
        Resource = var.admin_secret_arn
      },
      {
        Effect = "Allow",
        Action = [
          "kms:Decrypt"
        ],
        Resource = var.kms_key_arn
      }
    ]
  })
}

resource "aws_service_discovery_private_dns_namespace" "this" {
  name = "sentinel.local"
  vpc  = var.vpc_id
}

resource "aws_service_discovery_service" "backend" {
  for_each = toset(["users", "products", "orders"])
  name     = each.key
  dns_config {
    namespace_id   = aws_service_discovery_private_dns_namespace.this.id
    routing_policy = "MULTIVALUE"
    dns_records {
      ttl  = 10
      type = "A"
    }
  }
}

resource "aws_lb" "this" {
  name               = var.prefix
  load_balancer_type = "application"
  internal           = false
  subnets            = var.public_subnets
  security_groups    = [var.alb_sg]
}

resource "aws_lb_target_group" "gateway" {
  for_each             = toset(["a", "b"])
  name                 = "${var.prefix}-${each.key}"
  port                 = 8080
  protocol             = "HTTP"
  target_type          = "ip"
  vpc_id               = var.vpc_id
  deregistration_delay = 30
  health_check {
    path                = "/health"
    matcher             = "200"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }
}

resource "aws_lb_listener" "http_redirect" {
  count             = var.http_only ? 0 : 1
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

resource "aws_lb_listener" "production" {
  load_balancer_arn = aws_lb.this.arn
  port              = var.http_only ? 80 : 443
  protocol          = var.http_only ? "HTTP" : "HTTPS"
  certificate_arn   = var.http_only ? null : var.certificate_arn
  ssl_policy        = var.http_only ? null : "ELBSecurityPolicy-TLS13-1-2-2021-06"
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.gateway["a"].arn
  }
  lifecycle {
    ignore_changes = [default_action]
  }
}

resource "aws_ecs_task_definition" "gateway" {
  family                   = "${var.prefix}-gateway"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = var.task_cpu
  memory                   = var.task_memory
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task.arn
  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }
  container_definitions = jsonencode(jsondecode(local.gateway_task).containerDefinitions)
}

resource "aws_ecs_task_definition" "backend" {
  for_each                 = toset(["users", "products", "orders"])
  family                   = "${var.prefix}-${each.key}"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = var.task_cpu
  memory                   = var.task_memory
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task.arn
  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }
  container_definitions = jsonencode([
    {
      name                   = each.key,
      image                  = var.mock_image,
      essential              = true,
      user                   = "10001",
      readonlyRootFilesystem = true,
      stopTimeout            = 30,
      portMappings = [
        {
          containerPort = 8080,
          protocol      = "tcp"
        }
      ],
      environment = [
        {
          name  = "SERVICE_NAME",
          value = each.key
        }
      ],
      logConfiguration = {
        logDriver = "awslogs",
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.app.name,
          "awslogs-region"        = var.region,
          "awslogs-stream-prefix" = each.key
        }
      }
    }
  ])
}

resource "aws_ecs_service" "gateway" {
  name                              = "gateway"
  cluster                           = aws_ecs_cluster.this.id
  task_definition                   = aws_ecs_task_definition.gateway.arn
  desired_count                     = var.gateway_count
  launch_type                       = "FARGATE"
  health_check_grace_period_seconds = 30
  deployment_controller {
    type = "CODE_DEPLOY"
  }
  network_configuration {
    subnets          = var.private_subnets
    security_groups  = [var.gateway_sg]
    assign_public_ip = false
  }
  load_balancer {
    target_group_arn = aws_lb_target_group.gateway["a"].arn
    container_name   = "gateway"
    container_port   = 8080
  }
  lifecycle {
    ignore_changes = [task_definition, load_balancer]
  }
  depends_on            = [aws_iam_role_policy.execution, aws_lb_listener.production]
  wait_for_steady_state = false
}

resource "aws_ecs_service" "backend" {
  for_each        = toset(["users", "products", "orders"])
  name            = each.key
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.backend[each.key].arn
  desired_count   = var.backend_count
  launch_type     = "FARGATE"
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }
  network_configuration {
    subnets          = var.private_subnets
    security_groups  = [var.backend_sg]
    assign_public_ip = false
  }
  service_registries {
    registry_arn = aws_service_discovery_service.backend[each.key].arn
  }
  wait_for_steady_state = true
  depends_on            = [aws_iam_role_policy.execution]
}

output "cluster" {
  value = aws_ecs_cluster.this.name
}

output "service" {
  value = aws_ecs_service.gateway.name
}

output "execution_role_arn" {
  value = aws_iam_role.execution.arn
}

output "task_role_arn" {
  value = aws_iam_role.task.arn
}

output "log_group" {
  value = aws_cloudwatch_log_group.app.name
}

output "listener_arn" {
  value = aws_lb_listener.production.arn
}

output "lb_suffix" {
  value = aws_lb.this.arn_suffix
}

output "lb_dns" {
  value = aws_lb.this.dns_name
}

output "target_groups" {
  value = { for k, v in aws_lb_target_group.gateway : k => { name = v.name, suffix = v.arn_suffix, arn = v.arn } }
}

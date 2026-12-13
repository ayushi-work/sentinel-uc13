variable "prefix" {
  type = string
}

variable "kms_key_arn" {
  type = string
}

resource "aws_ecr_repository" "images" {
  for_each             = toset(["gateway", "mock"])
  name                 = "${var.prefix}-${each.key}"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = false
  encryption_configuration {
    encryption_type = "KMS"
    kms_key         = var.kms_key_arn
  }
  image_scanning_configuration {
    scan_on_push = true
  }
}

resource "aws_ecr_lifecycle_policy" "untagged" {
  for_each   = aws_ecr_repository.images
  repository = each.value.name
  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Expire only untagged images, retain all tagged rollback releases"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = 7
        }
        action = {
          type = "expire"
        }
      },
    ]
  })
}

output "uris" {
  value = { for k, v in aws_ecr_repository.images : k => v.repository_url }
}

output "arns" {
  value = { for k, v in aws_ecr_repository.images : k => v.arn }
}

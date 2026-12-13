variables {
  owner              = "test"
  ingress_cidrs      = ["192.0.2.1/32"]
  http_only          = true
  repository         = "example/sentinel"
  connection_arn     = "arn:aws:codeconnections:ap-south-1:123456789012:connection/12345678-1234-1234-1234-123456789012"
  notification_email = "test@example.com"
  gateway_image      = "123456789012.dkr.ecr.ap-south-1.amazonaws.com/sentinel-demo-gateway:abcdef"
  mock_image         = "123456789012.dkr.ecr.ap-south-1.amazonaws.com/sentinel-demo-mock:abcdef"
  initial_version    = "abcdef0123456789abcdef0123456789abcdef01"
  kms_key_arn        = "arn:aws:kms:ap-south-1:123456789012:key/12345678-1234-1234-1234-123456789012"
  admin_secret_arn   = "arn:aws:secretsmanager:ap-south-1:123456789012:secret:sentinel-demo/admin-token-AbCdEf"
  ecr_uris           = { gateway = "123456789012.dkr.ecr.ap-south-1.amazonaws.com/sentinel-demo-gateway", mock = "123456789012.dkr.ecr.ap-south-1.amazonaws.com/sentinel-demo-mock" }
  ecr_arns           = { gateway = "arn:aws:ecr:ap-south-1:123456789012:repository/sentinel-demo-gateway", mock = "arn:aws:ecr:ap-south-1:123456789012:repository/sentinel-demo-mock" }
}
mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
}
run "plan_demo" {
  command = plan

  assert {
    condition     = module.compute.service == "gateway"
    error_message = "Gateway must keep the CodeDeploy service name."
  }
  assert {
    condition     = length(module.observability.alarm_names) == 4
    error_message = "Both physical target groups require error and latency alarms."
  }
}

run "plan_ha_tls" {
  command = plan
  variables {
    egress_mode     = "ha"
    backend_count   = 2
    http_only       = false
    domain_name     = "sentinel.example.com"
    certificate_arn = "arn:aws:acm:ap-south-1:123456789012:certificate/12345678-1234-1234-1234-123456789012"
  }
}
run "plan_endpoint_egress" {
  command = plan
  variables {
    egress_mode = "endpoints"
  }
}

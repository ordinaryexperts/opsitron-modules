# modules/ecs-webapp/tests/alb_access_logs.tftest.hcl
#
# Plan-only tests for ALB access logs (alb_access_logs).
mock_provider "aws" {
  mock_resource "aws_lb" {
    defaults = {
      arn      = "arn:aws:elasticloadbalancing:us-east-1:123456789012:loadbalancer/app/ptest-dev1-alb/1234567890abcdef"
      dns_name = "ptest-dev1-alb-1234567890.us-east-1.elb.amazonaws.com"
      zone_id  = "Z35SXDOTRQ7X7K"
    }
  }
  mock_resource "aws_lb_target_group" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:targetgroup/ptest-dev1-tg/1234567890abcdef"
    }
  }
  mock_resource "aws_lb_listener" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:listener/app/ptest-dev1-alb/1234567890abcdef/abcdef1234567890"
    }
  }
  mock_resource "aws_iam_policy" {
    defaults = {
      arn = "arn:aws:iam::123456789012:policy/ptest-dev1-policy"
    }
  }
  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:123456789012:ptest-dev1-alerts"
    }
  }
  mock_resource "aws_kms_key" {
    defaults = {
      arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000000"
      key_id = "00000000-0000-0000-0000-000000000000"
    }
  }
  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::123456789012:role/ptest-dev1-role"
    }
  }
  mock_resource "aws_ssm_parameter" {
    defaults = {
      arn = "arn:aws:ssm:us-east-1:123456789012:parameter/ptest/dev1/value"
    }
  }
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
      arn        = "arn:aws:iam::123456789012:user/ptest"
      user_id    = "AIDAEXAMPLE"
    }
  }
  mock_data "aws_region" {
    defaults = {
      id     = "us-east-1"
      name   = "us-east-1"
      region = "us-east-1"
    }
  }
  mock_data "aws_ssm_parameter" {
    defaults = {
      value = "latest"
    }
  }
}

mock_provider "random" {}

variables {
  name                = "ptest"
  vpc_id              = "vpc-1234567890abcdef0"
  public_subnet_ids   = ["subnet-aaaaaaaaaaaaaaaaa", "subnet-bbbbbbbbbbbbbbbbb"]
  private_subnet_ids  = ["subnet-ccccccccccccccccc", "subnet-ddddddddddddddddd"]
  database_subnet_ids = ["subnet-eeeeeeeeeeeeeeeee", "subnet-fffffffffffffffff"]
  ecr_repository_url  = "123456789012.dkr.ecr.us-east-1.amazonaws.com/ptest"
  domain_name         = "ptest.example.com"
  route53_zone_id     = "Z000000000000000000000"
  acm_certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/00000000-0000-0000-0000-000000000000"
  environment         = "dev1"
  enable_worker       = true
}

run "access_logs_off_by_default" {
  command = plan

  assert {
    condition     = length(aws_lb.main.access_logs) == 0
    error_message = "with alb_access_logs = null the ALB must have no access_logs block"
  }
}

run "access_logs_with_bucket_and_prefix" {
  command = plan

  variables {
    alb_access_logs = {
      bucket = "lza-elb-access-logs-123456789012-us-east-1"
      prefix = "ptest-dev1"
    }
  }

  assert {
    condition     = aws_lb.main.access_logs[0].enabled == true
    error_message = "access logs must be enabled when alb_access_logs is set"
  }
  assert {
    condition     = aws_lb.main.access_logs[0].bucket == "lza-elb-access-logs-123456789012-us-east-1"
    error_message = "access logs must go to the supplied bucket"
  }
  assert {
    condition     = aws_lb.main.access_logs[0].prefix == "ptest-dev1"
    error_message = "access logs must use the supplied prefix"
  }
}

run "access_logs_prefix_is_optional" {
  command = plan

  variables {
    alb_access_logs = {
      bucket = "lza-elb-access-logs-123456789012-us-east-1"
    }
  }

  assert {
    condition     = aws_lb.main.access_logs[0].bucket == "lza-elb-access-logs-123456789012-us-east-1"
    error_message = "access logs must go to the supplied bucket without a prefix"
  }
}

run "access_logs_rejects_an_empty_bucket" {
  command = plan

  variables {
    alb_access_logs = {
      bucket = ""
    }
  }

  expect_failures = [var.alb_access_logs]
}

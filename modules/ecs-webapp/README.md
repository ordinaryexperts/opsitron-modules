# ECS Webapp Module

Deploys a containerized web application to AWS ECS Fargate with optional Aurora Serverless v2 database, ElastiCache Redis, S3 storage, background worker service, and SES email sending.

Designed for use with client accounts that already have VPCs provisioned (e.g., via Landing Zone Accelerator). The module takes VPC/subnet IDs as inputs rather than creating networking resources.

## Features

- ECS Fargate cluster with app service and ALB
- HTTPS with pre-provisioned ACM certificate and Route53 DNS
- Optional vanity domain via SNI certificate
- Auto-scaling (CPU and memory target tracking)
- CloudWatch log groups and alarms
- SNS alerts topic
- Generic environment variable and secrets injection
- Deployment circuit breaker with rollback
- ECS Exec support for interactive debugging

### Optional Components (Feature Flags)

| Flag | Default | Description |
|------|---------|-------------|
| `enable_rds` | `true` | Aurora Serverless v2 PostgreSQL with KMS encryption |
| `enable_redis` | `false` | ElastiCache Redis cluster |
| `enable_s3` | `false` | S3 bucket with encryption and CORS |
| `enable_worker` | `false` | Background worker service (same image, different command) |
| `enable_ses` | `false` | SES domain identity with DKIM and SPF |
| `enable_ses_event_publishing` | `false` | SNS topic receiving SES bounce, complaint and delivery events |

## Usage

### Minimal Example

```hcl
module "webapp" {
  source = "github.com/ordinaryexperts/platform-modules//modules/ecs-webapp?ref=ecs-webapp-v2.0.0"

  name                = "my-app"
  environment         = "dev1"
  vpc_id              = "vpc-abc123"
  public_subnet_ids   = ["subnet-pub1", "subnet-pub2"]
  private_subnet_ids  = ["subnet-priv1", "subnet-priv2"]
  ecr_repository_url  = "123456789012.dkr.ecr.us-west-2.amazonaws.com/my-app"
  domain_name         = "my-app-dev1-us-east-1.dev.example.net"
  route53_zone_id     = "Z1234567890"
  acm_certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/abc-123"

  database_subnet_ids = ["subnet-db1", "subnet-db2"]
}
```

### Full Example

```hcl
module "webapp" {
  source = "github.com/ordinaryexperts/platform-modules//modules/ecs-webapp?ref=ecs-webapp-v2.0.0"

  name                = "my-app"
  environment         = "prod1"
  vpc_id              = "vpc-abc123"
  public_subnet_ids   = ["subnet-pub1", "subnet-pub2"]
  private_subnet_ids  = ["subnet-priv1", "subnet-priv2"]
  ecr_repository_url  = "123456789012.dkr.ecr.us-west-2.amazonaws.com/my-app"
  domain_name         = "my-app-prod1-us-east-1.prod.example.net"
  route53_zone_id     = "Z1234567890"
  acm_certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/abc-123"

  # Optional vanity domain
  vanity_acm_certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/vanity-456"

  # ECS
  task_cpu      = 1024
  task_memory   = 2048
  desired_count = 2

  # Auto-scaling
  min_capacity     = 2
  max_capacity     = 20
  cpu_target_value = 60

  # RDS
  enable_rds                     = true
  database_subnet_ids            = ["subnet-db1", "subnet-db2"]
  database_name                  = "myapp"
  aurora_serverless_min_capacity = 1
  aurora_serverless_max_capacity = 8
  instance_count                 = 2

  # Redis
  enable_redis      = true
  redis_node_type   = "cache.t4g.small"

  # S3
  enable_s3 = true

  # Worker
  enable_worker        = true
  worker_command       = ["bin/rails", "solid_queue:start"]
  worker_task_cpu      = 512
  worker_task_memory   = 1024
  worker_desired_count = 2
  worker_stop_timeout  = 120

  # SES
  enable_ses                  = true
  enable_ses_event_publishing = true
  ses_event_webhook_path      = "/webhooks/ses"

  # Custom env vars (merged with computed infra vars)
  environment_variables = {
    RAILS_ENV                = "production"
    RAILS_LOG_TO_STDOUT      = "true"
    RAILS_SERVE_STATIC_FILES = "true"
  }

  # Custom secrets (merged with computed infra secrets)
  secrets = {
    GOOGLE_CLIENT_ID     = "arn:aws:secretsmanager:us-west-2:123456789012:secret:app-secrets:google_client_id::"
    GOOGLE_CLIENT_SECRET = "arn:aws:secretsmanager:us-west-2:123456789012:secret:app-secrets:google_client_secret::"
  }

  tags = {
    Project = "my-app"
    Owner   = "platform"
  }
}
```

## Worker Shutdown

On deploy or scale-in ECS sends SIGTERM to the worker container, waits `worker_stop_timeout` seconds, then sends SIGKILL. Job runners such as Solid Queue use that window to finish in-flight jobs and release the rest back to the ready queue; a job still running at SIGKILL is not requeued and is recorded as a process-exit failure that application-level retries cannot catch.

The variable is unset by default, which leaves the ECS default of 30 seconds. Set it to at least the duration of your longest job — `120` is the Fargate maximum:

```hcl
worker_stop_timeout = 120
```

The cost is deploy time: each worker task can take up to `worker_stop_timeout` seconds longer to stop. The web service is unaffected.

## SES Event Publishing

With `enable_ses = true` the module creates the configuration set, but by default that set publishes its bounce, complaint and delivery events nowhere. Setting `enable_ses_event_publishing = true` adds an SNS topic, a topic policy scoped to this account's configuration set, and the configuration-set event destination, and injects `AWS_SES_SNS_TOPIC_ARN` into the app and worker containers.

Set `ses_event_webhook_path` to have the module also subscribe `https://<domain_name><path>` to the topic. Leave it `null` to create the topic only and wire subscriptions yourself from the `ses_events_topic_arn` output.

Notes:

- `DELIVERY` is in the default `ses_event_types` deliberately. Bounce and complaint rates are fractions of *delivered* mail — that is the denominator mailbox providers and the SES reputation dashboard use — so dropping `DELIVERY` leaves those rates uncomputable, not merely approximate.
- The consumer endpoint is expected to fail closed: reject anything whose `TopicArn` does not match `AWS_SES_SNS_TOPIC_ARN`. An SNS signature alone is not authentication — every AWS account signs with the same regional certificates, so signature-only verification would let any AWS customer subscribe your endpoint to a topic of their own and publish fabricated complaints.
- Because the endpoint fails closed, it cannot confirm the subscription until tasks are running with `AWS_SES_SNS_TOPIC_ARN` set. The subscription therefore `depends_on` the app ECS service (which waits for steady state), so the first apply confirms rather than timing out. This also means the first apply that turns on event publishing needs `enabled = true`; a paused environment has no running task to confirm the subscription.

## Environment Variables

The module automatically injects infrastructure-related environment variables into the container. User-provided `environment_variables` are merged with (and take precedence over) these computed values:

| Variable | Condition | Source |
|----------|-----------|--------|
| `AWS_DEFAULT_REGION` | Always | Current AWS region |
| `AWS_ACCOUNT_ID` | Always | Current AWS account ID |
| `DATABASE_HOST` | `enable_rds` | Aurora cluster endpoint |
| `DATABASE_PORT` | `enable_rds` | Aurora cluster port |
| `DATABASE_NAME` | `enable_rds` | Aurora database name |
| `DATABASE_USERNAME` | `enable_rds` | Aurora master username |
| `REDIS_URL` | `enable_redis` | Full Redis connection URL |
| `AWS_S3_BUCKET` | `enable_s3` | S3 bucket name |
| `MAIL_FROM` | `enable_ses` | `no-reply@<domain_name>` — default `from:` for ActionMailer |
| `AWS_SES_CONFIGURATION_SET` | `enable_ses` | SES configuration set name (for bounce/complaint tracking) |
| `AWS_SES_SNS_TOPIC_ARN` | `enable_ses_event_publishing` | ARN of the SES events SNS topic — the webhook consumer compares incoming `TopicArn` against this |

## Secrets

Similarly, secrets are auto-injected and merged with user-provided `secrets`:

| Secret | Condition | Source |
|--------|-----------|--------|
| `APP_SECRET` | Always | Generated 128-char random string in SSM |
| `DATABASE_PASSWORD` | `enable_rds` | Generated random password in SSM |

## CI/CD Integration

The module creates an SSM parameter for the container image tag (`/{name}-{environment}/container-image-tag`). Your CI/CD pipeline should:

1. Build and push the image to ECR
2. Update the SSM parameter with the new tag
3. Update the ECS service to force a new deployment

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| `name` | Application name for resource naming | `string` | | yes |
| `vpc_id` | VPC ID | `string` | | yes |
| `public_subnet_ids` | Public subnet IDs for ALB (min 2) | `list(string)` | | yes |
| `private_subnet_ids` | Private subnet IDs for ECS tasks | `list(string)` | | yes |
| `ecr_repository_url` | ECR repository URL (without tag) | `string` | | yes |
| `domain_name` | FQDN for the service (e.g., `app-dev1-us-east-1.dev.example.net`) | `string` | | yes |
| `route53_zone_id` | Route53 hosted zone ID for DNS records | `string` | | yes |
| `acm_certificate_arn` | Pre-provisioned ACM certificate ARN covering `domain_name` | `string` | | yes |
| `vanity_acm_certificate_arn` | ACM cert ARN for vanity domain (SNI) | `string` | `""` | no |
| `environment` | Environment name | `string` | `"dev"` | no |
| `container_port` | Container port | `number` | `3000` | no |
| `health_check_path` | Health check path | `string` | `"/up"` | no |
| `task_cpu` | App task CPU units | `number` | `512` | no |
| `task_memory` | App task memory (MiB) | `number` | `1024` | no |
| `desired_count` | App task count | `number` | `1` | no |
| `initial_image_tag` | Initial image tag | `string` | `"latest"` | no |
| `container_command` | Override container command | `list(string)` | `null` | no |
| `enable_execute_command` | Enable ECS Exec | `bool` | `true` | no |
| `environment_variables` | Extra env vars | `map(string)` | `{}` | no |
| `secrets` | Extra secrets (name to ARN) | `map(string)` | `{}` | no |
| `min_capacity` | Min auto-scale tasks | `number` | `1` | no |
| `max_capacity` | Max auto-scale tasks | `number` | `10` | no |
| `cpu_target_value` | CPU scaling target % | `number` | `70` | no |
| `memory_target_value` | Memory scaling target % | `number` | `80` | no |
| `enable_rds` | Create Aurora database | `bool` | `true` | no |
| `enable_redis` | Create Redis cluster | `bool` | `false` | no |
| `enable_s3` | Create S3 bucket | `bool` | `false` | no |
| `enable_worker` | Create worker service | `bool` | `false` | no |
| `enable_ses` | Create SES identity | `bool` | `false` | no |
| `enable_ses_event_publishing` | Publish SES events to SNS | `bool` | `false` | no |
| `ses_event_types` | SES event types to publish | `list(string)` | `["BOUNCE", "COMPLAINT", "DELIVERY"]` | no |
| `ses_event_webhook_path` | Path on `domain_name` to subscribe to the events topic | `string` | `null` | no |
| `database_subnet_ids` | DB subnet IDs | `list(string)` | `[]` | when RDS enabled |
| `database_name` | Database name | `string` | `"app"` | no |
| `database_username` | DB master username | `string` | `"app"` | no |
| `postgres_version` | Aurora PostgreSQL version | `string` | `"17.7"` | no |
| `database_tags` | Extra tags for the Aurora cluster and instances only | `map(string)` | `{}` | no |
| `aurora_serverless_min_capacity` | Min ACU | `number` | `0.5` | no |
| `aurora_serverless_max_capacity` | Max ACU | `number` | `4` | no |
| `instance_count` | Aurora instance count | `number` | `1` | no |
| `redis_node_type` | Redis node type | `string` | `"cache.t4g.micro"` | no |
| `redis_num_cache_nodes` | Redis node count | `number` | `1` | no |
| `worker_command` | Worker command | `list(string)` | `null` | no |
| `worker_task_cpu` | Worker CPU units | `number` | `256` | no |
| `worker_task_memory` | Worker memory (MiB) | `number` | `512` | no |
| `worker_desired_count` | Worker task count | `number` | `1` | no |
| `worker_stop_timeout` | Seconds between SIGTERM and SIGKILL for the worker container (2-120; `null` = ECS default of 30) | `number` | `null` | no |
| `log_retention_days` | Log retention days | `number` | `365` | no |
| `log_kms_key_arn` | KMS key ARN for the module's CloudWatch log groups (`""` = AWS-managed encryption) | `string` | `""` | no |
| `tags` | Resource tags | `map(string)` | `{}` | no |
| `ssl_policy` | ALB SSL policy | `string` | `"ELBSecurityPolicy-TLS13-1-2-2021-06"` | no |
| `enable_deletion_protection` | Deletion protection | `bool` | `false` | no |
| `alb_access_logs` | ALB access logs: `{ bucket, prefix = optional }` (`null` = off). The bucket policy must allow Elastic Load Balancing to write | `object` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| `ecs_cluster_name` | ECS cluster name |
| `ecs_cluster_arn` | ECS cluster ARN |
| `ecs_service_name` | App service name |
| `alb_dns_name` | ALB DNS name |
| `alb_arn` | ALB ARN |
| `app_url` | Application URL (HTTPS) |
| `container_image_tag_parameter_name` | SSM parameter for image tag |
| `task_execution_role_arn` | Execution role ARN |
| `task_role_arn` | Task role ARN |
| `alb_security_group_id` | ALB security group ID |
| `ecs_security_group_id` | ECS security group ID |
| `sns_alerts_topic_arn` | SNS alerts topic ARN |
| `database_endpoint` | Aurora endpoint (if RDS enabled) |
| `database_name` | Database name (if RDS enabled) |
| `database_password_parameter_arn` | DB password SSM ARN (if RDS enabled) |
| `rds_cluster_arn` | Aurora cluster ARN (if RDS enabled) |
| `redis_endpoint` | Redis endpoint (if Redis enabled) |
| `redis_url` | Redis URL (if Redis enabled) |
| `s3_bucket_name` | S3 bucket name (if S3 enabled) |
| `s3_bucket_arn` | S3 bucket ARN (if S3 enabled) |
| `worker_service_name` | Worker service name (if worker enabled) |
| `ssm_ecs_worker_service_name_param` | SSM parameter for worker service name (null if worker disabled) |
| `ses_domain_identity_arn` | SES identity ARN (if SES enabled) |
| `ses_configuration_set_name` | SES configuration set name (if SES enabled) |
| `ses_events_topic_arn` | SES events SNS topic ARN (null unless event publishing enabled) |

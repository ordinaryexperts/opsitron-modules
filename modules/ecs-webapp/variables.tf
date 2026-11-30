# =============================================================================
# Required
# =============================================================================

variable "name" {
  description = "Resource name prefix (e.g., 'my-app-dev1'). Used for ECS cluster, service, ALB, and other AWS resource names. For SSM paths, set the 'application' variable separately."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]*$", var.name))
    error_message = "Name must start with a lowercase letter and contain only lowercase letters, numbers, and hyphens."
  }

  validation {
    condition     = length(var.name) <= 20
    error_message = "Name must be 20 characters or fewer to stay within AWS resource naming limits (ALB: 32 chars)."
  }
}

variable "vpc_id" {
  description = "VPC ID to deploy into"
  type        = string
}

variable "public_subnet_ids" {
  description = "Public subnet IDs for ALB (minimum 2, in different AZs)"
  type        = list(string)

  validation {
    condition     = length(var.public_subnet_ids) >= 2
    error_message = "At least 2 public subnets are required for the ALB."
  }
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for ECS tasks"
  type        = list(string)

  validation {
    condition     = length(var.private_subnet_ids) >= 1
    error_message = "At least 1 private subnet is required for ECS tasks."
  }
}

variable "ecr_repository_url" {
  description = "ECR repository URL (without tag)"
  type        = string
}

# =============================================================================
# Domain & DNS
# =============================================================================

variable "domain_name" {
  description = "Base domain name for HTTPS and DNS (e.g., example.com)"
  type        = string
}

variable "route53_zone_id" {
  description = "Route53 hosted zone ID for DNS records"
  type        = string
}

variable "acm_certificate_arn" {
  description = "ARN of a pre-provisioned ACM certificate for HTTPS. Must cover var.domain_name."
  type        = string
}

variable "vanity_acm_certificate_arn" {
  description = "ACM cert ARN for vanity domain. Attached as additional SNI cert on ALB listener."
  type        = string
  default     = ""
}

# =============================================================================
# ECS Configuration
# =============================================================================

variable "application" {
  description = "Application slug for SSM parameter paths (/{application}/{environment}/...). Used by the Platform deploy workflow to discover ECS config. Defaults to name if not set."
  type        = string
  default     = null
}

variable "environment" {
  description = "Environment name (e.g., dev1, stage1, prod1)"
  type        = string
  default     = "dev"
}

variable "container_port" {
  description = "Port the container listens on"
  type        = number
  default     = 3000
}

variable "health_check_path" {
  description = "Health check endpoint path"
  type        = string
  default     = "/up"
}

variable "task_cpu" {
  description = "CPU units for the app task (256, 512, 1024, 2048, 4096)"
  type        = number
  default     = 512
}

variable "task_memory" {
  description = "Memory (MiB) for the app task"
  type        = number
  default     = 1024
}

variable "desired_count" {
  description = "Desired number of app tasks"
  type        = number
  default     = 1
}

variable "initial_image_tag" {
  description = "Initial container image tag (managed by CI/CD after first deploy)"
  type        = string
  default     = "latest"
}

variable "container_command" {
  description = "Override container command (null uses Dockerfile CMD)"
  type        = list(string)
  default     = null
}

variable "enable_execute_command" {
  description = "Enable ECS Exec for interactive debugging"
  type        = bool
  default     = true
}

variable "environment_variables" {
  description = "Environment variables to pass to the container (merged with computed infra vars)"
  type        = map(string)
  default     = {}
}

variable "secrets" {
  description = "Secrets to pass to the container as map of name to SSM/SecretsManager ARN"
  type        = map(string)
  default     = {}
}

# =============================================================================
# Power State
# =============================================================================

variable "enabled" {
  description = "Set to false to scale all compute to zero and pause Aurora Serverless v2, while preserving all data (RDS cluster, snapshots, S3, ECR, secrets). Used by the Opsitron environment stop/start feature."
  type        = bool
  default     = true
}

variable "stopped_message_html" {
  description = "HTML body returned by the ALB when `enabled = false`, intercepting all traffic before it reaches the (empty) target group. Capped at 1024 bytes by ALB. Override per-app for branding; leave null/unset to use the canned 'environment paused' page (see local.stopped_message_html in alb.tf)."
  type        = string
  default     = null
  nullable    = true

  validation {
    condition     = var.stopped_message_html == null ? true : length(var.stopped_message_html) <= 1024
    error_message = "stopped_message_html must be 1024 bytes or fewer (ALB fixed-response limit), or null to use the module default."
  }
}

# =============================================================================
# Auto-Scaling
# =============================================================================

variable "min_capacity" {
  description = "Minimum number of app tasks"
  type        = number
  default     = 1
}

variable "max_capacity" {
  description = "Maximum number of app tasks"
  type        = number
  default     = 10
}

variable "cpu_target_value" {
  description = "Target CPU utilization percentage for auto-scaling"
  type        = number
  default     = 70
}

variable "memory_target_value" {
  description = "Target memory utilization percentage for auto-scaling"
  type        = number
  default     = 80
}

# =============================================================================
# Feature Flags
# =============================================================================

variable "enable_rds" {
  description = "Create Aurora Serverless v2 PostgreSQL database"
  type        = bool
  default     = true
}

variable "enable_redis" {
  description = "Create ElastiCache Redis cluster"
  type        = bool
  default     = false
}

variable "enable_s3" {
  description = "Create S3 storage bucket"
  type        = bool
  default     = false
}

variable "enable_worker" {
  description = "Create a worker service (same image, different command)"
  type        = bool
  default     = false
}

variable "enable_ses" {
  description = "Create SES domain identity for sending email (requires domain_name to be set)"
  type        = bool
  default     = false
}

variable "enable_ses_event_publishing" {
  description = "Publish SES bounce, complaint and delivery events from the configuration set to an SNS topic. Requires enable_ses = true; without it the configuration set emits events nowhere and the application cannot observe its own bounce and complaint rates."
  type        = bool
  default     = false
}

variable "enable_bedrock" {
  description = "Grant the ECS task role permission to invoke Anthropic Claude foundation models via AWS Bedrock (including cross-region inference profiles). Use this when the application calls Bedrock with the task role rather than an Anthropic API key."
  type        = bool
  default     = false
}

# =============================================================================
# RDS Configuration (when enable_rds = true)
# =============================================================================

variable "database_subnet_ids" {
  description = "Subnet IDs for the database (required when enable_rds = true)"
  type        = list(string)
  default     = []
}

variable "database_name" {
  description = "Name of the database to create"
  type        = string
  default     = "app"
}

variable "database_username" {
  description = "Master username for the database"
  type        = string
  default     = "app"
}

variable "postgres_version" {
  description = "Aurora PostgreSQL engine version"
  type        = string
  default     = "17.7"
}

variable "database_tags" {
  description = "Additional tags applied only to the Aurora cluster and its instances (e.g. backup or data-classification tags). Merged over the module's common tags; the module's Name and Engine tags always take precedence."
  type        = map(string)
  default     = {}
}

variable "aurora_serverless_min_capacity" {
  description = "Minimum ACU capacity for Aurora Serverless v2"
  type        = number
  default     = 0.5
}

variable "aurora_serverless_max_capacity" {
  description = "Maximum ACU capacity for Aurora Serverless v2"
  type        = number
  default     = 4
}

variable "instance_count" {
  description = "Number of Aurora cluster instances"
  type        = number
  default     = 1
}

# =============================================================================
# Redis Configuration (when enable_redis = true)
# =============================================================================

variable "redis_node_type" {
  description = "ElastiCache node type"
  type        = string
  default     = "cache.t4g.micro"
}

variable "redis_num_cache_nodes" {
  description = "Number of cache nodes"
  type        = number
  default     = 1
}

# =============================================================================
# Worker Configuration (when enable_worker = true)
# =============================================================================

variable "worker_command" {
  description = "Command for the worker container"
  type        = list(string)
  default     = null
}

variable "worker_task_cpu" {
  description = "CPU units for the worker task"
  type        = number
  default     = 256
}

variable "worker_task_memory" {
  description = "Memory (MiB) for the worker task"
  type        = number
  default     = 512
}

variable "worker_desired_count" {
  description = "Desired number of worker tasks"
  type        = number
  default     = 1
}

variable "worker_stop_timeout" {
  description = "Seconds ECS waits after SIGTERM before sending SIGKILL to the worker container. Raise this to give job runners time to drain in-flight work on deploy or scale-in. Leave null to use the ECS default of 30 seconds. Valid range for Fargate is 2-120."
  type        = number
  default     = null

  validation {
    condition     = var.worker_stop_timeout == null || try(var.worker_stop_timeout >= 2 && var.worker_stop_timeout <= 120, false)
    error_message = "worker_stop_timeout must be between 2 and 120 seconds (the Fargate maximum), or null to use the ECS default of 30."
  }
}

# =============================================================================
# SES Configuration (when enable_ses = true)
# =============================================================================

variable "ses_event_types" {
  description = "SES event types published to the events SNS topic when enable_ses_event_publishing = true. DELIVERY is included by default because bounce and complaint rates are only meaningful as a fraction of delivered mail - drop it and those rates cannot be computed at all."
  type        = list(string)
  default     = ["BOUNCE", "COMPLAINT", "DELIVERY"]

  validation {
    condition = length(var.ses_event_types) > 0 && alltrue([
      for event_type in var.ses_event_types : contains([
        "SEND",
        "REJECT",
        "BOUNCE",
        "COMPLAINT",
        "DELIVERY",
        "OPEN",
        "CLICK",
        "RENDERING_FAILURE",
        "DELIVERY_DELAY",
        "SUBSCRIPTION",
      ], event_type)
    ])
    error_message = "ses_event_types must be a non-empty list drawn from SEND, REJECT, BOUNCE, COMPLAINT, DELIVERY, OPEN, CLICK, RENDERING_FAILURE, DELIVERY_DELAY, SUBSCRIPTION."
  }
}

variable "ses_event_webhook_path" {
  description = "Path on the application's own domain that receives SES events, e.g. \"/webhooks/ses\". When set, the module subscribes https://<domain_name><path> to the events SNS topic. Leave null to create the topic only and wire subscriptions elsewhere via the ses_events_topic_arn output."
  type        = string
  default     = null

  validation {
    condition     = var.ses_event_webhook_path == null || can(regex("^/", var.ses_event_webhook_path))
    error_message = "ses_event_webhook_path must start with a forward slash, e.g. \"/webhooks/ses\"."
  }
}

# =============================================================================
# Other
# =============================================================================

variable "log_retention_days" {
  description = "CloudWatch log retention in days"
  type        = number
  default     = 365
}

variable "log_kms_key_arn" {
  description = "ARN of a KMS key used to encrypt the module's CloudWatch log groups. Empty disables CMK encryption (no kms_key_id set). The key policy must grant the CloudWatch Logs service principal usage."
  type        = string
  default     = ""
}

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}

variable "ssl_policy" {
  description = "SSL policy for the HTTPS listener"
  type        = string
  default     = "ELBSecurityPolicy-TLS13-1-2-2021-06"
}

variable "alb_access_logs" {
  description = "Write ALB access logs to this S3 bucket (and optional key prefix). null (the default) leaves access logs off. The bucket policy must let Elastic Load Balancing write to it, as the Landing Zone Accelerator's central ELB access log bucket does."
  type = object({
    bucket = string
    prefix = optional(string)
  })
  default = null

  validation {
    condition     = var.alb_access_logs == null || try(length(var.alb_access_logs.bucket) > 0, false)
    error_message = "alb_access_logs.bucket must be a bucket name."
  }
}

variable "enable_deletion_protection" {
  description = "Enable deletion protection (auto-enabled for prod environments regardless of this setting)"
  type        = bool
  default     = false
}

variable "environment" {
  description = "Environment name"
  type        = string
  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "Environment must be dev, staging, or prod."
  }
}

variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Project name for tagging"
  type        = string
  default     = "TicketBooking"
}

variable "terraform_state_bucket" {
  description = "S3 bucket that stores Terraform remote state."
  type        = string
}

variable "terraform_state_region" {
  description = "AWS region of the Terraform remote state S3 bucket."
  type        = string
  default     = "us-east-1"
}

# MongoDB Mode ("atlas" or "ec2")
variable "mongodb_mode" {
  description = "MongoDB hosting mode: 'atlas' (MongoDB Atlas) or 'ec2' (self-hosted MongoDB on EC2 inside VPC)"
  type        = string
  default     = "atlas"
  validation {
    condition     = contains(["atlas", "ec2"], var.mongodb_mode)
    error_message = "mongodb_mode must be 'atlas' or 'ec2'."
  }
}

# Self-hosted MongoDB on EC2 options (used when mongodb_mode = "ec2")
variable "mongodb_ec2_instance_type" {
  description = "EC2 instance type for self-hosted MongoDB (Free Tier eligible: m7i-flex.large, c7i-flex.large, t4g.small)"
  type        = string
  default     = "m7i-flex.large"
}

variable "mongodb_ec2_major_version" {
  description = "MongoDB major version for EC2 self-hosted installation"
  type        = string
  default     = "8.0"
}

variable "mongodb_ec2_replica_set_name" {
  description = "Replica set name for self-hosted MongoDB"
  type        = string
  default     = "rs0"
}

variable "mongodb_ec2_volume_size_gb" {
  description = "Dedicated gp3 EBS volume size (GiB) for self-hosted MongoDB data"
  type        = number
  default     = 30
}

variable "mongodb_ec2_wired_tiger_cache_gb" {
  description = "WiredTiger cache size in GB (0 = default)"
  type        = number
  default     = 0
}

# MongoDB Atlas (only required when mongodb_mode = "atlas")
variable "mongodb_public_key" {
  description = "MongoDB Atlas public key (required only when mongodb_mode = 'atlas')"
  type        = string
  sensitive   = true
  default     = ""
}

variable "mongodb_private_key" {
  description = "MongoDB Atlas private key (required only when mongodb_mode = 'atlas')"
  type        = string
  sensitive   = true
  default     = ""
}

variable "mongodb_org_id" {
  description = "MongoDB Atlas organization ID (required only when mongodb_mode = 'atlas')"
  type        = string
  sensitive   = true
  default     = ""
}

variable "mongodb_version" {
  description = "MongoDB version"
  type        = string
  default     = "7.0"
}

variable "mongodb_major_version" {
  description = "MongoDB major version"
  type        = string
  default     = "7.0"
}

variable "mongodb_instance_size" {
  description = "MongoDB instance size"
  type        = string
  default     = "M10"
}

variable "mongodb_region" {
  description = "MongoDB region"
  type        = string
  default     = "us-east-1"
}

variable "mongodb_disk_size_gb" {
  description = "MongoDB disk size"
  type        = number
  default     = 10
}

variable "mongodb_username" {
  description = "MongoDB username"
  type        = string
  sensitive   = true
}

variable "mongodb_password" {
  description = "MongoDB password"
  type        = string
  sensitive   = true
}

variable "mongodb_enable_private_endpoint" {
  description = "Enable MongoDB private endpoint"
  type        = bool
  default     = false
}

variable "mongodb_enable_outage_test" {
  description = "Enable MongoDB outage test"
  type        = bool
  default     = false
}

# Amazon MQ
variable "enable_amazon_mq" {
  description = "Create a managed Amazon MQ broker; disable when an account policy blocks mq:CreateBroker"
  type        = bool
  default     = true
}

variable "rabbitmq_version" {
  description = "RabbitMQ version"
  type        = string
  default     = "3.12.13"
}

variable "mq_instance_type" {
  description = "MQ instance type"
  type        = string
  default     = "mq.t3.micro"
}

variable "mq_deployment_mode" {
  description = "MQ deployment mode"
  type        = string
  default     = "ACTIVE_STANDBY_MULTI_AZ"
}

variable "mq_admin_username" {
  description = "MQ admin username"
  type        = string
  sensitive   = true
}

variable "mq_admin_password" {
  description = "MQ admin password"
  type        = string
  sensitive   = true
}

variable "mq_max_connections" {
  description = "MQ max connections"
  type        = number
  default     = 2048
}

variable "mq_channel_max" {
  description = "MQ channel max"
  type        = number
  default     = 2048
}

variable "enable_cloudwatch_logs" {
  description = "Enable CloudWatch logs"
  type        = bool
  default     = true
}

variable "log_retention_days" {
  description = "Log retention days"
  type        = number
  default     = 365
}

# Managed Redis (disabled by default to keep dev cost low)
variable "enable_redis" {
  description = "Create ElastiCache Redis for shared rate limiting"
  type        = bool
  default     = false
}

variable "redis_node_type" {
  description = "ElastiCache Redis node type"
  type        = string
  default     = "cache.t4g.micro"
}

variable "redis_engine_version" {
  description = "Redis engine version"
  type        = string
  default     = "7.1"
}

variable "redis_num_cache_clusters" {
  description = "Redis cache nodes; one node is cost optimized, multiple nodes enable failover"
  type        = number
  default     = 1
}

variable "redis_multi_az_enabled" {
  description = "Enable Redis Multi-AZ when replicas are configured"
  type        = bool
  default     = false
}

variable "redis_auth_token" {
  description = "Redis AUTH token; provide through a sensitive tfvars/CI input when Redis is enabled"
  type        = string
  sensitive   = true
  default     = ""
}

variable "redis_apply_immediately" {
  description = "Apply Redis changes immediately"
  type        = bool
  default     = false
}

variable "redis_snapshot_retention_limit" {
  description = "Number of daily Redis snapshots to retain"
  type        = number
  default     = 1
}

variable "mongodb_backup_enabled" {
  description = "Enable MongoDB Atlas cloud backup"
  type        = bool
  default     = true
}

variable "mongodb_pit_enabled" {
  description = "Enable MongoDB Atlas point-in-time recovery"
  type        = bool
  default     = true
}

variable "queue_depth_threshold" {
  description = "Queue depth threshold"
  type        = number
  default     = 100
}

variable "tags" {
  description = "Common tags"
  type        = map(string)
  default     = {}
}

# Development Environment Configuration (Trial/Cost-Optimized)
# File: infra/aws/terraform/environments/dev/terraform.tfvars

environment  = "dev"
aws_region   = "ap-southeast-2"
project_name = "TicketBooking"

# VPC Configuration (Minimizing to 2 AZs for ALB requirement -> 2 NAT Gateways)
vpc_cidr        = "10.0.0.0/16"
public_subnets  = ["10.0.1.0/24", "10.0.2.0/24"]
private_subnets = ["10.0.11.0/24", "10.0.12.0/24"]

# EKS Configuration (Ultra-cheap nodes)
kubernetes_version = "1.35"

# System Node Group (On-Demand, ARM64 Free Tier)
system_node_group_desired_size   = 2
system_node_group_min_size       = 2
system_node_group_max_size       = 2
system_node_group_instance_types = ["t4g.small"] # ARM64 Free Tier (2 vCPU / 2 GB RAM)

# App Node Group (Spot, horizontally expanded for load testing)
app_spot_node_group_desired_size   = 4
app_spot_node_group_min_size       = 2
app_spot_node_group_max_size       = 8
app_spot_node_group_instance_types = ["t4g.small"] # ARM64 Free Tier (2 vCPU / 2 GB RAM)

# Critical App On-Demand Node Group (keeps booking/check-in stable under load)
app_on_demand_node_group_desired_size   = 3
app_on_demand_node_group_min_size       = 2
app_on_demand_node_group_max_size       = 6
app_on_demand_node_group_instance_types = ["t4g.small"] # ARM64 Free Tier (2 vCPU / 2 GB RAM)

# MongoDB Hosting Mode:
# - "ec2"   (Recommended for dev/load-test: self-hosted MongoDB 8.0 on Free-Tier EC2 inside Private Subnet, gp3 3000 IOPS, <1ms latency, no Atlas API keys needed)
# - "atlas" (MongoDB Atlas M0 Free Tier)
mongodb_mode                     = "ec2"
mongodb_ec2_instance_type        = "m7i-flex.large" # Free Tier eligible (2 vCPU / 8 GB RAM); or "t4g.small" (2 vCPU / 2 GB ARM64)
mongodb_ec2_major_version        = "8.0"
mongodb_ec2_volume_size_gb       = 30
mongodb_ec2_wired_tiger_cache_gb = 3 # ~3 GB on 8 GB RAM (set 0.75 if switching to t4g.small)

# MongoDB Atlas (used only if mongodb_mode = "atlas")
mongodb_version        = "7.0"
mongodb_major_version  = "7.0"
mongodb_instance_size  = "M0" # Free tier
mongodb_region         = "AP_SOUTHEAST_2"
mongodb_disk_size_gb   = 0 # Unused for M0
mongodb_database       = "ticket_booking"
mongodb_backup_enabled = false
mongodb_pit_enabled    = false
enable_cloudwatch_logs = false
log_retention_days     = 1

# Amazon MQ is blocked by this account's Organizations SCP; dev runs RabbitMQ in EKS.
enable_amazon_mq = false

# RabbitMQ (Free Tier Eligible)
rabbitmq_version   = "3.13"
mq_instance_type   = "mq.m7g.medium"   # Cheapest supported instance in ap-southeast-2
mq_deployment_mode = "SINGLE_INSTANCE" # Cheaper than ACTIVE_STANDBY

# Managed Redis (matches live dev-ticketstage-redis cluster)
enable_redis             = true
redis_node_type          = "cache.t4g.small"
redis_engine_version     = "7.1"
redis_num_cache_clusters = 2
redis_multi_az_enabled   = true

# CloudFront
cloudfront_cache_default_ttl = 3600
enable_waf_logging           = false # Account SCP blocks KMS tagging in us-east-1
enable_cloudfront_access_logs = false # Account SCP blocks S3 bucket ACL calls required by legacy CloudFront logs

# Monitoring
alert_email = ""

# Additional Tags
tags = {
  Environment = "dev"
  CostCenter  = "trial"
  ManagedBy   = "Terraform"
}

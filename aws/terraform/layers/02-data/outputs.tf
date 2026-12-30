output "mongodb_mode" {
  description = "Active MongoDB deployment mode ('atlas' or 'ec2')"
  value       = var.mongodb_mode
}

output "mongodb_cluster_id" {
  description = "MongoDB cluster or EC2 instance ID"
  value       = var.mongodb_mode == "atlas" ? module.mongodb_atlas[0].cluster_id : module.mongodb_ec2[0].instance_id
}

output "mongodb_connection_string" {
  description = "MongoDB connection string"
  value       = var.mongodb_mode == "atlas" ? module.mongodb_atlas[0].cluster_connection_string : module.mongodb_ec2[0].authenticated_connection_string
  sensitive   = true
}

output "mongodb_srv_connection_string" {
  description = "MongoDB SRV connection string (Atlas) or direct URI (EC2)"
  value       = var.mongodb_mode == "atlas" ? module.mongodb_atlas[0].cluster_srv_connection_string : module.mongodb_ec2[0].authenticated_connection_string
  sensitive   = true
}

output "mongodb_ec2_instance_id" {
  description = "Self-hosted MongoDB EC2 instance ID (null in atlas mode)"
  value       = var.mongodb_mode == "ec2" ? module.mongodb_ec2[0].instance_id : null
}

output "mongodb_ec2_private_ip" {
  description = "Self-hosted MongoDB EC2 private IP (null in atlas mode)"
  value       = var.mongodb_mode == "ec2" ? module.mongodb_ec2[0].private_ip : null
}

output "mongodb_ec2_security_group_id" {
  description = "Self-hosted MongoDB EC2 security group ID (null in atlas mode)"
  value       = var.mongodb_mode == "ec2" ? module.mongodb_ec2[0].security_group_id : null
}

output "mq_broker_id" {
  description = "MQ broker ID"
  value       = var.enable_amazon_mq ? module.amazon_mq[0].broker_id : null
}

output "mq_broker_arn" {
  description = "MQ broker ARN"
  value       = var.enable_amazon_mq ? module.amazon_mq[0].broker_arn : null
}

output "mq_broker_endpoint" {
  description = "MQ broker endpoint"
  value       = var.enable_amazon_mq ? module.amazon_mq[0].broker_endpoint : null
}

output "mq_broker_ip_address" {
  description = "MQ broker IP address"
  value       = var.enable_amazon_mq ? module.amazon_mq[0].broker_ip_address : null
}

output "mq_connection_string" {
  description = "MQ connection string"
  value       = var.enable_amazon_mq ? module.amazon_mq[0].broker_connection_string : null
  sensitive   = true
}

output "redis_replication_group_id" {
  description = "Managed Redis replication group ID"
  value       = module.elasticache_redis.replication_group_id
}

output "redis_endpoint" {
  description = "Managed Redis primary endpoint"
  value       = module.elasticache_redis.endpoint
}

output "redis_port" {
  description = "Managed Redis port"
  value       = module.elasticache_redis.port
}

output "redis_enabled" {
  value = var.enable_redis
}

output "redis_url" {
  description = "Sensitive TLS Redis URL for secret injection"
  value       = module.elasticache_redis.redis_url
  sensitive   = true
}

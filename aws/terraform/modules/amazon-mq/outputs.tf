output "broker_id" {
  description = "MQ broker ID"
  value       = aws_mq_broker.rabbitmq.id
}

output "broker_arn" {
  description = "MQ broker ARN"
  value       = aws_mq_broker.rabbitmq.arn
}

output "broker_endpoint" {
  description = "MQ broker endpoint"
  value       = aws_mq_broker.rabbitmq.instances[0].console_url
}

output "broker_amqp_endpoint" {
  description = "MQ broker AMQPS endpoint"
  value       = try(aws_mq_broker.rabbitmq.instances[0].endpoints[0], "")
}

output "broker_connection_string" {
  description = "Connection string for applications (AMQPS TLS 5671)"
  value       = replace(try(aws_mq_broker.rabbitmq.instances[0].endpoints[0], ""), "amqps://", "amqps://${urlencode(var.admin_username)}:${urlencode(var.admin_password)}@")
  sensitive   = true
}

output "broker_ip_address" {
  description = "Broker IP address"
  value       = aws_mq_broker.rabbitmq.instances[0].ip_address
}

output "security_group_id" {
  description = "Security group ID for MQ"
  value       = aws_security_group.mq.id
}

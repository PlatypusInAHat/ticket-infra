output "instance_id" {
  description = "EC2 instance ID running MongoDB"
  value       = aws_instance.mongodb.id
}

output "private_ip" {
  description = "Private IP address of the MongoDB EC2 instance"
  value       = aws_instance.mongodb.private_ip
}

output "security_group_id" {
  description = "Security group ID of the MongoDB EC2 instance"
  value       = aws_security_group.mongodb.id
}

output "connection_string" {
  description = "MongoDB base URI without credentials (use with authSource=admin&replicaSet=rs0&directConnection=true)"
  value       = "mongodb://${aws_instance.mongodb.private_ip}:27017"
}

output "authenticated_connection_string" {
  description = "Full MongoDB connection string with credentials for TicketStage services"
  value       = "mongodb://${urlencode(var.database_username)}:${urlencode(var.database_password)}@${aws_instance.mongodb.private_ip}:27017/ticket-booking?authSource=admin&replicaSet=${var.replica_set_name}&directConnection=true"
  sensitive   = true
}

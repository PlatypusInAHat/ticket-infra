variable "environment" {
  description = "Environment name (dev, staging, prod)"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID"
  type        = string
}

variable "subnet_id" {
  description = "Private subnet ID where MongoDB EC2 will run"
  type        = string
}

variable "eks_nodes_security_group_id" {
  description = "EKS nodes security group ID allowed to reach port 27017"
  type        = string
}

variable "allowed_cidr_blocks" {
  description = "Additional private CIDR blocks (e.g. private subnets) allowed to reach port 27017"
  type        = list(string)
  default     = []
}

variable "instance_type" {
  description = "EC2 instance type (Free Tier eligible examples: m7i-flex.large, c7i-flex.large, t4g.small)"
  type        = string
  default     = "m7i-flex.large"
}

variable "mongodb_major_version" {
  description = "MongoDB major version to install (e.g. 8.0 or 7.0)"
  type        = string
  default     = "8.0"
}

variable "replica_set_name" {
  description = "Single-node replica set name (required for multi-document transactions)"
  type        = string
  default     = "rs0"
}

variable "database_username" {
  description = "MongoDB root/admin username"
  type        = string
  sensitive   = true
}

variable "database_password" {
  description = "MongoDB root/admin password"
  type        = string
  sensitive   = true
}

variable "data_volume_size_gb" {
  description = "Size of dedicated gp3 EBS data volume in GiB"
  type        = number
  default     = 30
}

variable "data_volume_iops" {
  description = "Provisioned IOPS for gp3 EBS data volume (3000 included free with gp3)"
  type        = number
  default     = 3000
}

variable "data_volume_throughput" {
  description = "Provisioned throughput MB/s for gp3 EBS data volume (125 included free with gp3)"
  type        = number
  default     = 125
}

variable "wired_tiger_cache_gb" {
  description = "WiredTiger cache size in GB (0 = MongoDB default ~50% of RAM - 1GB)"
  type        = number
  default     = 0
}

variable "delete_data_volume_on_termination" {
  description = "Delete EBS data volume when EC2 instance is terminated (true for dev, false for prod)"
  type        = bool
  default     = true
}

variable "tags" {
  description = "Common tags"
  type        = map(string)
  default     = {}
}

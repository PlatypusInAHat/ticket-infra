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

variable "endpoint_public_access" {
  description = "Enable public API server endpoint"
  type        = bool
  default     = false
}

variable "cluster_endpoint_public_access_cidrs" {
  description = "CIDRs allowed to access the public API server endpoint"
  type        = list(string)
  default     = []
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

variable "kubernetes_version" {
  description = "Kubernetes version"
  type        = string
  default     = "1.35"
}

variable "manage_vpc_cni_addon" {
  description = "Manage the Amazon VPC CNI EKS add-on from Terraform."
  type        = bool
  default     = true
}

variable "manage_ebs_csi_addon" {
  description = "Manage the Amazon EBS CSI EKS add-on."
  type        = bool
  default     = true
}

variable "vpc_cni_enable_network_policy" {
  description = "Enable Kubernetes NetworkPolicy enforcement in the Amazon VPC CNI add-on."
  type        = bool
  default     = true
}

variable "vpc_cni_enable_policy_event_logs" {
  description = "Enable policy event logs for the VPC CNI network policy agent."
  type        = bool
  default     = true
}

# System Node Group
variable "system_node_group_desired_size" {
  description = "Desired size for system node group"
  type        = number
  default     = 2
}

variable "system_node_group_min_size" {
  description = "Min size for system node group"
  type        = number
  default     = 2
}

variable "system_node_group_max_size" {
  description = "Max size for system node group"
  type        = number
  default     = 4
}

variable "system_node_group_instance_types" {
  description = "Instance types for system nodes"
  type        = list(string)
  default     = ["t4g.medium", "t4g.large"]
}

# App Spot Node Group
variable "app_spot_node_group_desired_size" {
  description = "Desired size for app spot node group"
  type        = number
  default     = 2
}

variable "app_spot_node_group_min_size" {
  description = "Min size for app spot node group"
  type        = number
  default     = 2
}

variable "app_spot_node_group_max_size" {
  description = "Max size for app spot node group"
  type        = number
  default     = 10
}

variable "app_spot_node_group_instance_types" {
  description = "Instance types for app spot nodes"
  type        = list(string)
  default     = ["t4g.medium", "t4g.large", "m7g.medium", "m7g.large"]
}

# Critical App On-Demand Node Group
variable "app_on_demand_node_group_desired_size" {
  description = "Desired size for critical app On-Demand node group"
  type        = number
  default     = 2
}

variable "app_on_demand_node_group_min_size" {
  description = "Min size for critical app On-Demand node group"
  type        = number
  default     = 2
}

variable "app_on_demand_node_group_max_size" {
  description = "Max size for critical app On-Demand node group"
  type        = number
  default     = 6
}

variable "app_on_demand_node_group_instance_types" {
  description = "Instance types for critical app On-Demand nodes"
  type        = list(string)
  default     = ["m7g.medium", "m7g.large", "t4g.large"]
}

variable "tags" {
  description = "Common tags"
  type        = map(string)
  default     = {}
}

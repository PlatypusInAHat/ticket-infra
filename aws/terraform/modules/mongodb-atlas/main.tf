# MongoDB Atlas Module
# Creates MongoDB Atlas cluster for production data storage

terraform {
  required_version = ">= 1.5"
  required_providers {
    mongodbatlas = {
      source  = "mongodb/mongodbatlas"
      version = "~> 1.14"
    }
  }
}

# MongoDB Atlas Project
resource "mongodbatlas_project" "main" {
  name   = "${var.environment}-project"
  org_id = var.mongodb_org_id

  lifecycle {
    ignore_changes = [teams]
  }
}

# MongoDB Atlas Cluster
locals {
  is_free_tier = var.instance_size_name == "M0"
}

resource "mongodbatlas_cluster" "main" {
  project_id = mongodbatlas_project.main.id
  name       = "${var.environment}-cluster"

  provider_name               = local.is_free_tier ? "TENANT" : var.cloud_provider
  backing_provider_name       = local.is_free_tier ? var.cloud_provider : null
  provider_instance_size_name = var.instance_size_name
  provider_region_name        = var.mongodb_region

  # Backup configuration
  backup_enabled = local.is_free_tier ? false : var.backup_enabled
  pit_enabled    = local.is_free_tier ? false : var.pit_enabled

  # Performance settings (not configurable on M0)
  auto_scaling_disk_gb_enabled = local.is_free_tier ? false : var.auto_scaling_disk_gb
  disk_size_gb                 = local.is_free_tier ? null : var.disk_size_gb

  # Monitoring (M0 always tracks latest LTS)
  mongo_db_major_version = local.is_free_tier ? null : var.mongodb_major_version

  lifecycle {
    ignore_changes = [disk_size_gb, mongo_db_major_version]

    precondition {
      condition = var.environment != "prod" || (
        var.backup_enabled &&
        var.pit_enabled &&
        try(tonumber(trimprefix(var.instance_size_name, "M")), 0) >= 10
      )
      error_message = "Production MongoDB Atlas must use M10 or larger with backup and PITR enabled."
    }
  }

  depends_on = [
    mongodbatlas_project.main,
    mongodbatlas_project_ip_access_list.aws_vpc
  ]
}

# IP Whitelist for VPC
resource "mongodbatlas_project_ip_access_list" "aws_vpc" {
  project_id = mongodbatlas_project.main.id
  cidr_block = var.vpc_cidr
  comment    = var.ip_whitelist_comment
}

# IP Whitelist for NAT Gateway public IPs (required for EKS egress to public M0)
resource "mongodbatlas_project_ip_access_list" "nat_gateways" {
  for_each = toset(var.nat_gateway_ips)

  project_id = mongodbatlas_project.main.id
  cidr_block = "${each.value}/32"
  comment    = "${var.environment} AWS NAT Gateway"
}

# Database User
resource "mongodbatlas_database_user" "app" {
  project_id         = mongodbatlas_project.main.id
  auth_database_name = var.auth_database_name
  username           = var.database_username
  password           = var.database_password

  roles {
    role_name     = var.database_role
    database_name = var.auth_database_name
  }

  scopes {
    name = mongodbatlas_cluster.main.name
    type = var.scope_type
  }

  depends_on = [mongodbatlas_cluster.main]
}

# Private Endpoint for AWS VPC (optional, for enhanced security)
resource "mongodbatlas_privatelink_endpoint" "aws" {
  count         = var.enable_private_endpoint ? 1 : 0
  project_id    = mongodbatlas_project.main.id
  provider_name = var.cloud_provider
  region        = var.mongodb_region

  depends_on = [mongodbatlas_project.main]
}

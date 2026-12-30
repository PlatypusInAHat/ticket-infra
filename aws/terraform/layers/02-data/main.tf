# Layer 2: Data
# This layer sets up data services:
# - MongoDB Atlas for document database
# - Amazon MQ for RabbitMQ message queue

# Data source for networking layer outputs
data "terraform_remote_state" "networking" {
  backend = "s3"

  config = {
    bucket = var.terraform_state_bucket
    key    = "${var.environment}/00-networking/terraform.tfstate"
    region = var.terraform_state_region
  }
}

data "aws_eks_cluster" "main" {
  name = "${var.environment}-eks"
}

module "mongodb_atlas" {
  count  = var.mongodb_mode == "atlas" ? 1 : 0
  source = "../../modules/mongodb-atlas"

  environment             = var.environment
  mongodb_org_id          = var.mongodb_org_id
  mongodb_version         = var.mongodb_version
  mongodb_major_version   = var.mongodb_major_version
  instance_size_name      = var.mongodb_instance_size
  mongodb_region          = var.mongodb_region
  disk_size_gb            = var.mongodb_disk_size_gb
  backup_enabled          = var.mongodb_backup_enabled
  pit_enabled             = var.mongodb_pit_enabled
  vpc_cidr                = data.terraform_remote_state.networking.outputs.vpc_cidr
  nat_gateway_ips         = try(data.terraform_remote_state.networking.outputs.nat_gateway_ips, [])
  database_username       = var.mongodb_username
  database_password       = var.mongodb_password
  enable_private_endpoint = var.mongodb_enable_private_endpoint
  enable_outage_test      = var.mongodb_enable_outage_test
}

module "mongodb_ec2" {
  count  = var.mongodb_mode == "ec2" ? 1 : 0
  source = "../../modules/mongodb-ec2"

  environment                       = var.environment
  vpc_id                            = data.terraform_remote_state.networking.outputs.vpc_id
  subnet_id                         = data.terraform_remote_state.networking.outputs.private_subnets[0]
  eks_nodes_security_group_id       = data.terraform_remote_state.networking.outputs.eks_nodes_security_group_id
  allowed_cidr_blocks               = [data.terraform_remote_state.networking.outputs.vpc_cidr]
  instance_type                     = var.mongodb_ec2_instance_type
  mongodb_major_version             = var.mongodb_ec2_major_version
  replica_set_name                  = var.mongodb_ec2_replica_set_name
  database_username                 = var.mongodb_username
  database_password                 = var.mongodb_password
  data_volume_size_gb               = var.mongodb_ec2_volume_size_gb
  wired_tiger_cache_gb              = var.mongodb_ec2_wired_tiger_cache_gb
  delete_data_volume_on_termination = var.environment == "dev"

  tags = local.common_tags
}

module "amazon_mq" {
  count  = var.enable_amazon_mq ? 1 : 0
  source = "../../modules/amazon-mq"

  environment                 = var.environment
  vpc_id                      = data.terraform_remote_state.networking.outputs.vpc_id
  vpc_cidr                    = data.terraform_remote_state.networking.outputs.vpc_cidr
  subnet_ids                  = data.terraform_remote_state.networking.outputs.private_subnets
  eks_nodes_security_group_id = data.terraform_remote_state.networking.outputs.eks_nodes_security_group_id

  rabbitmq_version = var.rabbitmq_version
  instance_type    = var.mq_instance_type
  deployment_mode  = var.mq_deployment_mode
  admin_username   = var.mq_admin_username
  admin_password   = var.mq_admin_password

  mq_ingress_rules = [
    {
      from_port       = 5672
      to_port         = 5672
      protocol        = "tcp"
      security_groups = [data.terraform_remote_state.networking.outputs.eks_nodes_security_group_id]
      description     = "RabbitMQ AMQP"
    },
    {
      from_port   = 15672
      to_port     = 15672
      protocol    = "tcp"
      cidr_blocks = [data.terraform_remote_state.networking.outputs.vpc_cidr]
      description = "RabbitMQ Management UI"
    },
    {
      from_port       = 5671
      to_port         = 5671
      protocol        = "tcp"
      security_groups = [data.terraform_remote_state.networking.outputs.eks_nodes_security_group_id]
      description     = "RabbitMQ AMQPS (TLS)"
    }
  ]

  enable_cloudwatch_logs = var.enable_cloudwatch_logs
  log_retention_days     = var.log_retention_days
  queue_depth_threshold  = var.queue_depth_threshold
  max_connections        = var.mq_max_connections
  channel_max            = var.mq_channel_max

  tags = local.common_tags
}

module "elasticache_redis" {
  source = "../../modules/elasticache-redis"

  enable_redis                = var.enable_redis
  environment                 = var.environment
  vpc_id                      = data.terraform_remote_state.networking.outputs.vpc_id
  vpc_cidr                    = data.terraform_remote_state.networking.outputs.vpc_cidr
  subnet_ids                  = data.terraform_remote_state.networking.outputs.private_subnets
  eks_nodes_security_group_id   = data.terraform_remote_state.networking.outputs.eks_nodes_security_group_id
  eks_cluster_security_group_id = data.aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
  node_type                     = var.redis_node_type
  engine_version              = var.redis_engine_version
  num_cache_clusters          = var.redis_num_cache_clusters
  multi_az_enabled            = var.redis_multi_az_enabled
  auth_token                  = var.redis_auth_token
  apply_immediately           = var.redis_apply_immediately
  snapshot_retention_limit    = var.redis_snapshot_retention_limit

  tags = local.common_tags
}

locals {
  common_tags = merge(
    var.tags,
    {
      Environment = var.environment
      ManagedBy   = "Terraform"
      Layer       = "Data"
    }
  )
}

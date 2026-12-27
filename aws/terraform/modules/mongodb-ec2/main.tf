# Self-Hosted MongoDB 8.0 on EC2 (Private Subnet, Single-Node Replica Set rs0)
# Cost-optimized alternative to MongoDB Atlas M0/M10 with gp3 3000 IOPS & <1ms VPC latency.

terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.5"
    }
  }
}

locals {
  # Detect ARM64 vs x86_64 from instance family prefix (t4g, m7g, c7g, r7g, etc.)
  is_arm64 = can(regex("^[a-z][0-9]+g", var.instance_type))
  ami_arch = local.is_arm64 ? "arm64" : "x86_64"
}

data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-${local.ami_arch}"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  filter {
    name   = "root-device-type"
    values = ["ebs"]
  }
}

resource "random_password" "replica_keyfile" {
  length  = 64
  special = false
}

# Security Group: allow MongoDB 27017 only from private subnets / EKS nodes SG
resource "aws_security_group" "mongodb" {
  name_prefix = "${var.environment}-mongodb-ec2-"
  description = "Security group for self-hosted MongoDB EC2 instance"
  vpc_id      = var.vpc_id

  ingress {
    description     = "MongoDB from EKS node security group"
    from_port       = 27017
    to_port         = 27017
    protocol        = "tcp"
    security_groups = [var.eks_nodes_security_group_id]
  }

  dynamic "ingress" {
    for_each = length(var.allowed_cidr_blocks) > 0 ? [1] : []
    content {
      description = "MongoDB from private subnets (covers EKS cluster SG pods)"
      from_port   = 27017
      to_port     = 27017
      protocol    = "tcp"
      cidr_blocks = var.allowed_cidr_blocks
    }
  }

  egress {
    description = "Allow outbound HTTPS/DNS for package installation and SSM"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, {
    Name = "${var.environment}-mongodb-ec2-sg"
  })

  lifecycle {
    create_before_destroy = true
  }
}

# IAM Role for SSM Session Manager (no SSH port 22 needed)
resource "aws_iam_role" "mongodb" {
  name_prefix = "${var.environment}-mongodb-ec2-"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      }
    ]
  })

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.mongodb.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "mongodb" {
  name_prefix = "${var.environment}-mongodb-ec2-"
  role        = aws_iam_role.mongodb.name

  tags = var.tags
}

resource "aws_instance" "mongodb" {
  ami                         = data.aws_ami.al2023.id
  instance_type               = var.instance_type
  subnet_id                   = var.subnet_id
  vpc_security_group_ids      = [aws_security_group.mongodb.id]
  iam_instance_profile        = aws_iam_instance_profile.mongodb.name
  associate_public_ip_address = false

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 16
    encrypted             = true
    delete_on_termination = true
  }

  ebs_block_device {
    device_name           = "/dev/xvdf"
    volume_type           = "gp3"
    volume_size           = var.data_volume_size_gb
    iops                  = var.data_volume_iops
    throughput            = var.data_volume_throughput
    encrypted             = true
    delete_on_termination = var.delete_data_volume_on_termination
  }

  user_data = base64encode(templatefile("${path.module}/user_data.sh.tftpl", {
    mongodb_major_version = var.mongodb_major_version
    mongodb_username      = var.database_username
    mongodb_password      = var.database_password
    replica_set_name      = var.replica_set_name
    replica_keyfile       = random_password.replica_keyfile.result
    wired_tiger_cache_gb  = var.wired_tiger_cache_gb
  }))

  user_data_replace_on_change = false

  tags = merge(var.tags, {
    Name = "${var.environment}-ticketstage-mongodb"
    Role = "mongodb-primary"
  })
}

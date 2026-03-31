##############################################################################
# modules/monitoring/main.tf
#
# Provisions a dedicated EC2 instance for Prometheus and Grafana.
# Ansible (roles/prometheus and roles/grafana) handles the actual
# installation and configuration post-provisioning.
#
# Endpoints are stored in SSM Parameter Store so Ansible and app servers
# can discover them without hardcoding.
##############################################################################

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

data "aws_ami" "amazon_linux_2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

###############################################################################
# Elastic IP for stable Grafana/Prometheus access
###############################################################################

resource "aws_eip" "monitoring" {
  domain = "vpc"

  tags = merge(var.common_tags, {
    Name = "${var.project}-${var.environment}-monitoring-eip"
  })
}

###############################################################################
# Monitoring EC2 Instance
###############################################################################

resource "aws_instance" "monitoring" {
  ami                    = data.aws_ami.amazon_linux_2023.id
  instance_type          = var.instance_type
  subnet_id              = var.public_subnet_id
  vpc_security_group_ids = [var.monitoring_sg_id]
  iam_instance_profile   = var.monitoring_instance_profile_name
  key_name               = var.key_name

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_size           = 30
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true
  }

  user_data = base64encode(<<-EOF
    #!/bin/bash
    dnf update -y
    dnf install -y amazon-ssm-agent
    systemctl enable --now amazon-ssm-agent
    # Prometheus and Grafana installed and configured by Ansible
    echo "Monitoring instance ready for Ansible provisioning" > /var/log/monitoring-bootstrap.log
  EOF
  )

  tags = merge(var.common_tags, {
    Name        = "${var.project}-${var.environment}-monitoring"
    Role        = "monitoring"
    Environment = var.environment
  })
}

resource "aws_eip_association" "monitoring" {
  instance_id   = aws_instance.monitoring.id
  allocation_id = aws_eip.monitoring.id
}

###############################################################################
# SSM Parameters — service discovery for other components
###############################################################################

resource "aws_ssm_parameter" "prometheus_url" {
  name  = "/${var.environment}/monitoring/prometheus_url"
  type  = "String"
  value = "http://${aws_eip.monitoring.public_ip}:9090"

  tags = var.common_tags
}

resource "aws_ssm_parameter" "grafana_url" {
  name  = "/${var.environment}/monitoring/grafana_url"
  type  = "String"
  value = "http://${aws_eip.monitoring.public_ip}:3000"

  tags = var.common_tags
}

resource "aws_ssm_parameter" "monitoring_private_ip" {
  name  = "/${var.environment}/monitoring/private_ip"
  type  = "String"
  value = aws_instance.monitoring.private_ip

  tags = var.common_tags
}

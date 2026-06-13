terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.40.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# ─────────────────────────────────────────────
# Data sources
# ─────────────────────────────────────────────

# AMI: Deep Learning Base AMI with Single CUDA (Amazon Linux 2023) — CUDA pré-instalado
data "aws_ami" "deep_learning_gpu" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["Deep Learning Base AMI with Single CUDA (Amazon Linux 2023) *"]
  }

  filter {
    name   = "state"
    values = ["available"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }
}

data "aws_vpc" "default" {
  default = true
}

# ─────────────────────────────────────────────
# Security Group — sem inbound (sem SSH)
# ─────────────────────────────────────────────
resource "aws_security_group" "transcription_ec2" {
  name        = "voice-transcription-ec2-sg"
  description = "Outbound-only SG for transcription EC2 (no inbound needed)"
  vpc_id      = data.aws_vpc.default.id

  # Sem regras inbound — a instância não precisa receber conexões
  egress {
    description = "HTTPS - download de modelos e acesso ao S3"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "HTTP - fallback para mirrors de pacotes"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Project     = "voice-transcription"
    Environment = "transient"
    ManagedBy   = "terraform"
  }
}

# ─────────────────────────────────────────────
# User Data — script executado na inicialização
# ─────────────────────────────────────────────
locals {
  user_data = templatefile("${path.module}/user_data.sh.tpl", {
    bucket_name  = var.bucket_name
    input_s3_key = var.input_s3_key
    language     = var.language
    model        = var.model
    file_prefix  = var.file_prefix
  })
}

# ─────────────────────────────────────────────
# EC2 Instance (efêmera)
# ─────────────────────────────────────────────
resource "aws_instance" "transcription" {
  ami                    = data.aws_ami.deep_learning_gpu.id
  instance_type          = var.instance_type
  iam_instance_profile   = var.instance_profile_name
  vpc_security_group_ids = [aws_security_group.transcription_ec2.id]

  # Spot instance para redução de custo (~70%)
  dynamic "instance_market_options" {
    for_each = var.use_spot ? [1] : []
    content {
      market_type = "spot"
      spot_options {
        instance_interruption_behavior = "terminate"
        spot_instance_type             = "one-time"
      }
    }
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 30  # GB — espaço para modelo large-v3 (~10 GB) + áudio
    delete_on_termination = true
    encrypted             = true
  }

  user_data_base64            = base64encode(local.user_data)
  user_data_replace_on_change = true

  # Termina a instância quando desligada (shutdown -h now → terminate)
  instance_initiated_shutdown_behavior = var.use_spot ? null : "terminate"

  tags = {
    Project     = "voice-transcription"
    Environment = "transient"
    ManagedBy   = "terraform"
    AudioFile   = var.input_s3_key
    FilePrefix  = var.file_prefix
  }
}

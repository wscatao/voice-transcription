terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.40.0"
    }
  }

  # Recomendado: armazenar state em S3 após o bucket ser criado
  # backend "s3" {
  #   bucket = "voice-transcription-tfstate"
  #   key    = "permanent/terraform.tfstate"
  #   region = "us-east-1"
  # }
}

provider "aws" {
  region = var.aws_region
}

# ─────────────────────────────────────────────
# S3 Bucket (permanente)
# ─────────────────────────────────────────────
resource "aws_s3_bucket" "transcription" {
  bucket = var.bucket_name

  tags = {
    Project     = "voice-transcription"
    Environment = "production"
    ManagedBy   = "terraform"
  }
}

resource "aws_s3_bucket_versioning" "transcription" {
  bucket = aws_s3_bucket.transcription.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "transcription" {
  bucket = aws_s3_bucket.transcription.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "transcription" {
  bucket                  = aws_s3_bucket.transcription.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ─────────────────────────────────────────────
# IAM Role para a EC2 (permanente)
# ─────────────────────────────────────────────
resource "aws_iam_role" "ec2_transcription" {
  name = "voice-transcription-ec2-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })

  tags = {
    Project   = "voice-transcription"
    ManagedBy = "terraform"
  }
}

resource "aws_iam_role_policy" "ec2_s3_access" {
  name = "voice-transcription-s3-access"
  role = aws_iam_role.ec2_transcription.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "S3BucketAccess"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:ListBucket"
        ]
        Resource = [
          aws_s3_bucket.transcription.arn,
          "${aws_s3_bucket.transcription.arn}/*"
        ]
      }
    ]
  })
}

resource "aws_iam_instance_profile" "ec2_transcription" {
  name = "voice-transcription-instance-profile"
  role = aws_iam_role.ec2_transcription.name
}

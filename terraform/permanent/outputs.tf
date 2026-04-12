output "bucket_name" {
  description = "Name of the S3 bucket"
  value       = aws_s3_bucket.transcription.bucket
}

output "bucket_arn" {
  description = "ARN of the S3 bucket"
  value       = aws_s3_bucket.transcription.arn
}

output "instance_profile_name" {
  description = "Name of the IAM instance profile for EC2"
  value       = aws_iam_instance_profile.ec2_transcription.name
}

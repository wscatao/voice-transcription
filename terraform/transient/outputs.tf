output "instance_id" {
  description = "ID of the EC2 instance"
  value       = aws_instance.transcription.id
}

output "instance_public_ip" {
  description = "Public IP of the EC2 instance (if assigned)"
  value       = aws_instance.transcription.public_ip
}

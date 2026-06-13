variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "bucket_name" {
  description = "Name of the S3 bucket"
  type        = string
}

variable "input_s3_key" {
  description = "S3 key of the audio file to transcribe (e.g. input/audio.mp3)"
  type        = string
}

variable "language" {
  description = "Language of the audio (e.g. pt, en)"
  type        = string
  default     = "pt"
}

variable "model" {
  description = "Whisper model to use (tiny, base, small, medium, large-v3)"
  type        = string
  default     = "large-v3"
}

variable "instance_type" {
  description = "EC2 instance type (must be GPU-capable)"
  type        = string
  default     = "g4dn.xlarge"
}

variable "instance_profile_name" {
  description = "Name of the IAM instance profile created by the permanent module"
  type        = string
  default     = "voice-transcription-instance-profile"
}

variable "use_spot" {
  description = "Use spot instance for ~70% cost reduction (not recommended — spot doesn't support instanceInitiatedShutdownBehavior)"
  type        = bool
  default     = false
}

variable "file_prefix" {
  description = "Standardized file prefix: YYYYMMDD-<description> (e.g. 20260514-assembleia-alexandria)"
  type        = string
}

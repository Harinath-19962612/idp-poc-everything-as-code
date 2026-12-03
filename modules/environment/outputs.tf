output "vpc_id" {
  description = "VPC ID"
  value       = aws_vpc.this.id
}

output "private_subnet_ids" {
  description = "Private subnet IDs"
  value       = aws_subnet.private[*].id
}

output "data_bucket_name" {
  description = "Data bucket name"
  value       = aws_s3_bucket.data.bucket
}

output "flow_log_group" {
  description = "Flow log group name"
  value       = aws_cloudwatch_log_group.flow_logs.name
}

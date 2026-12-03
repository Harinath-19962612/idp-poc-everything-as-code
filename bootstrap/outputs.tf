output "state_bucket" {
  description = "State bucket for envs/*"
  value       = aws_s3_bucket.state.bucket
}

output "aws_account_id" {
  description = "Set as repo variable AWS_ACCOUNT_ID"
  value       = local.account_id
}

output "role_arns" {
  description = "Pipeline roles (assumed via OIDC)"
  value = {
    plan = aws_iam_role.plan.arn
    dev  = aws_iam_role.apply["dev"].arn
    prod = aws_iam_role.apply["prod"].arn
  }
}

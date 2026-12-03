# idp-poc-everything-as-code

Lab for Terraform + GitHub Actions with OIDC to AWS (no stored AWS keys).

- `bootstrap/` - state bucket, GitHub OIDC provider and IAM roles (applied once by an admin)
- `modules/environment/` - VPC, private subnets, flow logs, S3 bucket + tests
- `envs/dev`, `envs/prod` - environment configs, separate state
- `.github/workflows/` - PR checks, deploy, destroy, trust check

PRs run fmt, validate, `terraform test`, tflint, Checkov and a read-only plan.
Merging to `main` deploys dev, then prod after approval.

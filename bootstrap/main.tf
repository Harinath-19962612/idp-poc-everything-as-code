# One-time setup (run by an admin): state bucket, GitHub OIDC provider and
# the IAM roles the pipeline assumes. Everything else is deployed by CI.

terraform {
  required_version = ">= 1.11.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      project    = "idp-poc"
      managed_by = "terraform"
      part       = "bootstrap"
    }
  }
}

data "aws_caller_identity" "current" {}

locals {
  account_id   = data.aws_caller_identity.current.account_id
  state_bucket = "idp-poc-tfstate-${local.account_id}"
  repo         = "${var.github_owner}/${var.github_repo}"
  # GitHub's sub claim now includes owner/repo IDs (owner@id/repo@id)
  repo_with_ids = "${var.github_owner}@${var.github_owner_id}/${var.github_repo}@${var.github_repo_id}"
  github_oidc   = "token.actions.githubusercontent.com"
}

# Terraform state bucket
resource "aws_s3_bucket" "state" {
  # checkov:skip=CKV_AWS_18:No access-log bucket in this lab
  # checkov:skip=CKV_AWS_144:Single region lab
  # checkov:skip=CKV_AWS_145:SSE-S3 is enough for the lab, KMS for prod use
  # checkov:skip=CKV2_AWS_62:No event consumers
  bucket = local.state_bucket

  # lab only - allows clean-up. Set to false for real state buckets
  force_destroy = true
}

resource "aws_s3_bucket_lifecycle_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    id     = "keep-old-state-90-days"
    status = "Enabled"

    filter {}

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }

    noncurrent_version_expiration {
      noncurrent_days = 90
    }
  }
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# GitHub Actions OIDC provider
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://${local.github_oidc}"
  client_id_list = ["sts.amazonaws.com"]
}

# Trust policies - exact sub match per job context, no wildcards
data "aws_iam_policy_document" "trust" {
  for_each = {
    plan = "pull_request"
    dev  = "environment:dev"
    prod = "environment:prod"
  }

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.github_oidc}:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.github_oidc}:sub"
      # new format (with IDs) + old name-only format
      values = [
        "repo:${local.repo_with_ids}:${each.value}",
        "repo:${local.repo}:${each.value}",
      ]
    }
  }
}

# Read-only role for PR plans
resource "aws_iam_role" "plan" {
  name                 = "idp-poc-plan-readonly"
  description          = "Pull request checks: read-only plan for dev and prod"
  assume_role_policy   = data.aws_iam_policy_document.trust["plan"].json
  max_session_duration = 3600
}

resource "aws_iam_role_policy_attachment" "plan_readonly" {
  role       = aws_iam_role.plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

# read state, write only the lock file
data "aws_iam_policy_document" "plan_state" {
  statement {
    sid       = "ListStateBucket"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.state.arn]
  }

  statement {
    sid       = "ReadState"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.state.arn}/*"]
  }

  statement {
    sid       = "StateLockFileOnly"
    actions   = ["s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.state.arn}/*.tflock"]
  }
}

resource "aws_iam_role_policy" "plan_state" {
  name   = "terraform-state-read"
  role   = aws_iam_role.plan.id
  policy = data.aws_iam_policy_document.plan_state.json
}

# Apply roles, one per environment
data "aws_iam_policy_document" "apply" {
  for_each = toset(["dev", "prod"])

  statement {
    sid       = "ListStateBucket"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.state.arn]
  }

  statement {
    sid       = "ReadWriteOwnState"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.state.arn}/${each.key}/*"]
  }

  statement {
    sid       = "ManageOwnEnvBucket"
    actions   = ["s3:*"]
    resources = ["arn:aws:s3:::idp-poc-${each.key}-*", "arn:aws:s3:::idp-poc-${each.key}-*/*"]
  }

  statement {
    sid = "ManageOwnLogGroups"
    actions = [
      "logs:CreateLogGroup", "logs:DeleteLogGroup", "logs:PutRetentionPolicy",
      "logs:DeleteRetentionPolicy", "logs:TagResource", "logs:UntagResource",
      "logs:ListTagsForResource", "logs:ListTagsLogGroup", "logs:TagLogGroup",
    ]
    resources = ["arn:aws:logs:${var.aws_region}:${local.account_id}:log-group:/idp-poc/${each.key}/*"]
  }

  statement {
    sid       = "DescribeLogGroups"
    actions   = ["logs:DescribeLogGroups"]
    resources = ["*"]
  }

  # most VPC actions don't support resource-level permissions, so limit by region
  # TODO: add tag conditions (aws:RequestTag / aws:ResourceTag)
  statement {
    sid = "ManageVpcNetworking"
    actions = [
      "ec2:CreateVpc", "ec2:DeleteVpc", "ec2:ModifyVpcAttribute", "ec2:DescribeVpcs",
      "ec2:DescribeVpcAttribute", "ec2:CreateSubnet", "ec2:DeleteSubnet", "ec2:DescribeSubnets",
      "ec2:ModifySubnetAttribute", "ec2:CreateTags", "ec2:DeleteTags", "ec2:DescribeTags",
      "ec2:DescribeSecurityGroups", "ec2:DescribeSecurityGroupRules",
      "ec2:RevokeSecurityGroupIngress", "ec2:RevokeSecurityGroupEgress",
      "ec2:AuthorizeSecurityGroupIngress", "ec2:AuthorizeSecurityGroupEgress",
      "ec2:DescribeNetworkAcls", "ec2:DescribeRouteTables", "ec2:DescribeAvailabilityZones",
      "ec2:DescribeNetworkInterfaces", "ec2:DescribeAccountAttributes",
      "ec2:CreateFlowLogs", "ec2:DeleteFlowLogs", "ec2:DescribeFlowLogs",
    ]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.aws_region]
    }
  }

  # flow log delivery role
  statement {
    sid = "ManageFlowLogRole"
    actions = [
      "iam:CreateRole", "iam:DeleteRole", "iam:GetRole", "iam:TagRole", "iam:UntagRole",
      "iam:PutRolePolicy", "iam:DeleteRolePolicy", "iam:GetRolePolicy",
      "iam:ListRolePolicies", "iam:ListAttachedRolePolicies", "iam:ListInstanceProfilesForRole",
      "iam:PassRole",
    ]
    resources = ["arn:aws:iam::${local.account_id}:role/idp-poc-${each.key}-*"]
  }
}

resource "aws_iam_role" "apply" {
  for_each = toset(["dev", "prod"])

  name                 = "idp-poc-apply-${each.key}"
  description          = "Deploy workflow: apply the ${each.key} environment only"
  assume_role_policy   = data.aws_iam_policy_document.trust[each.key].json
  max_session_duration = 3600
}

resource "aws_iam_role_policy" "apply" {
  for_each = toset(["dev", "prod"])

  name   = "apply-${each.key}-environment"
  role   = aws_iam_role.apply[each.key].id
  policy = data.aws_iam_policy_document.apply[each.key].json
}

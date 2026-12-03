# Unit tests - mocked AWS provider, no credentials needed (run in CI)

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }

  # aws_flow_log validates ARNs, so the mocks need real-looking ones
  mock_resource "aws_cloudwatch_log_group" {
    defaults = {
      arn = "arn:aws:logs:eu-west-2:123456789012:log-group:/idp-poc/dev/vpc-flow-logs"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::123456789012:role/idp-poc-dev-flowlogs"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

variables {
  environment = "dev"
  vpc_cidr    = "10.10.0.0/16"
  tags = {
    project = "idp-poc"
  }
}

run "bucket_name_follows_the_naming_rule" {
  command = plan

  assert {
    condition     = aws_s3_bucket.data.bucket == "idp-poc-dev-data-123456789012"
    error_message = "Bucket name must be idp-poc-<env>-data-<account id>; the apply role only allows that pattern."
  }
}

run "bucket_is_never_public" {
  command = plan

  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.data.block_public_acls,
      aws_s3_bucket_public_access_block.data.block_public_policy,
      aws_s3_bucket_public_access_block.data.ignore_public_acls,
      aws_s3_bucket_public_access_block.data.restrict_public_buckets,
    ])
    error_message = "All four S3 public access block settings must be true."
  }
}

run "bucket_is_encrypted_and_versioned" {
  command = plan

  assert {
    condition = alltrue([
      for r in aws_s3_bucket_server_side_encryption_configuration.data.rule :
      r.apply_server_side_encryption_by_default[0].sse_algorithm == "AES256"
    ])
    error_message = "Bucket must be encrypted at rest."
  }

  assert {
    condition     = aws_s3_bucket_versioning.data.versioning_configuration[0].status == "Enabled"
    error_message = "Bucket versioning must be enabled."
  }
}

run "network_has_two_private_subnets_inside_the_vpc_range" {
  command = plan

  assert {
    condition     = length(aws_subnet.private) == 2
    error_message = "The environment needs exactly two private subnets."
  }

  assert {
    condition     = aws_subnet.private[0].cidr_block == "10.10.0.0/24" && aws_subnet.private[1].cidr_block == "10.10.1.0/24"
    error_message = "Subnets must be carved from the VPC range."
  }
}

run "default_security_group_has_no_rules" {
  command = apply # mocked, nothing is created

  assert {
    condition     = length(aws_default_security_group.this.ingress) == 0 && length(aws_default_security_group.this.egress) == 0
    error_message = "The default security group must allow no traffic."
  }
}

run "every_resource_is_tagged_with_its_environment" {
  command = plan

  assert {
    condition     = aws_vpc.this.tags["environment"] == "dev" && aws_s3_bucket.data.tags["project"] == "idp-poc"
    error_message = "Resources must carry the environment and project tags."
  }
}

run "wrong_environment_name_is_rejected" {
  command = plan

  variables {
    environment = "test"
  }

  expect_failures = [var.environment]
}

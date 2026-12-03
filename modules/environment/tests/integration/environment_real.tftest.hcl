# Integration test - creates and destroys real resources (needs AWS creds)
# terraform test -test-directory=tests/integration

provider "aws" {
  region = "eu-west-2"
}

variables {
  environment = "dev"
  name_suffix = "-it"
  vpc_cidr    = "10.99.0.0/16"
  tags = {
    project = "idp-poc"
    purpose = "integration-test"
  }
}

run "real_environment_is_built_correctly" {
  command = apply

  assert {
    condition     = startswith(output.data_bucket_name, "idp-poc-dev-data-it-")
    error_message = "Bucket was not created with the expected name."
  }

  assert {
    condition     = length(output.private_subnet_ids) == 2
    error_message = "Expected two private subnets."
  }

  assert {
    condition     = aws_flow_log.this.id != ""
    error_message = "VPC flow logs were not enabled."
  }
}

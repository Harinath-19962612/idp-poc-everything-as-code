variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "eu-west-2"
}

variable "github_owner" {
  description = "GitHub owner (user or org)"
  type        = string
}

variable "github_owner_id" {
  description = "GitHub owner ID (from the OIDC sub claim)"
  type        = string
}

variable "github_repo_id" {
  description = "GitHub repo ID (from the OIDC sub claim)"
  type        = string
}

variable "github_repo" {
  description = "Repository name"
  type        = string
  default     = "idp-poc-everything-as-code"
}

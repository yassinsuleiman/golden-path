variable "state_bucket_name" {
  description = "S3 bucket used for Terraform remote state"
  type        = string
  default     = "golden-path-state-673664038538"
}

variable "state_keys" {
  description = "Authorised Terraform state object keys"
  type        = set(string)
  default = [
    "dev/terraform.tfstate",
    "prod/terraform.tfstate",
    "shared/terraform.tfstate"
  ]
}
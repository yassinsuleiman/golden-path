terraform {
  backend "s3" {
    bucket       = "golden-path-state-673664038538"
    key          = "prod/terraform.tfstate"
    region       = "eu-west-2"
    encrypt      = true
    use_lockfile = true
  }
}
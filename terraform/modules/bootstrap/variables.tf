variable "aws_region" {
  description = "AWS region for infrastructure deployment"
  type        = string
}


variable "budget_alert_emails" {
  description = "Email addresses for AWS budget alerts"
  type        = list(string)
  sensitive   = true
}
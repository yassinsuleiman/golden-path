variable "cluster_name" {
  description = "The name of the EKS cluster"
  type        = string
}

variable "namespace" {
  description = "The Kubernetes namespace"
  type        = string
}

variable "service_account" {
  description = "The Kubernetes service account"
  type        = string
}

variable "role_name" {
  description = "The name of the IAM role to create"
  type        = string
}

variable "policy_arns" {
  description = "The list of IAM policy ARNs to attach to the workload role"
  type        = list(string)
  default     = []
}

variable "cluster_arn" {
  description = "The ARN of the EKS cluster"
  type        = string
}

variable "tags" {
  description = "Tags to apply to the IAM role"
  type        = map(string)
  default     = {}
}
variable "cluster_name" {
  description = "The name of the EKS cluster"
  type        = string
  default     = "team-charlie-cluster"
}

variable "tags" {
  description = "Tags to apply to IAM resources"
  type        = map(string)
}
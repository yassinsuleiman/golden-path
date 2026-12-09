variable "cluster_name" {
  description = "The name of the EKS cluster"
  type        = string
  default     = "team-charlie-cluster"
}

variable "vpc_name" {
  description = "The name of the VPC"
  type        = string
}

variable "vpc_cidr" {
  description = "The CIDR block for the VPC"
  type        = string
}

variable "aws_region" {
  description = "The AWS region"
  type        = string
}

variable "availability_zones" {
  description = "The availability zones for the VPC"
  type        = list(string)
}

variable "public_subnet_cidrs" {
  description = "The CIDR blocks for the public subnets"
  type        = list(string)
}

variable "private_subnet_cidrs" {
  description = "The CIDR blocks for the private subnets"
  type        = list(string)
}

variable "cluster_version" {
  description = "The version of the EKS cluster"
  type        = string
}

variable "private_subnet_ids" {
  description = "The IDs of the private subnets"
  type        = list(string)
}

variable "public_access_cidrs" {
  description = "The CIDR blocks allowed for public access to the EKS cluster"
  type        = list(string)
}

variable "instance_types" {
  description = "The instance types for the EKS node group"
  type        = list(string)
}

variable "capacity_type" {
  description = "The capacity type for the EKS node group"
  type        = string
}

variable "desired_size" {
  description = "The desired size of the EKS node group"
  type        = number
}

variable "max_size" {
  description = "The maximum size of the EKS node group"
  type        = number
}

variable "min_size" {
  description = "The minimum size of the EKS node group"
  type        = number
}

variable "max_unavailable" {
  description = "The maximum number of unavailable nodes during an update"
  type        = number
}

variable "default_tags" {
  description = "Default tags to apply to resources"
  type        = map(string)

  default = {
    Team        = "platform"
    Service     = "platform"
    Environment = "shared"
    CostCentre  = "engineering"
  }

  validation {
    condition = alltrue([
      for key in ["Team", "Service", "Environment", "CostCentre"] : trimspace(lookup(var.default_tags, key, "")) != ""
    ])
    error_message = "The tags 'Team', 'Service', 'Environment', and 'CostCentre' must all be provided and non-empty."
  }
}


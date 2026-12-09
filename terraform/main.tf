module "iam" {
  source       = "./modules/iam"
  cluster_name = var.cluster_name
  tags         = var.default_tags
}

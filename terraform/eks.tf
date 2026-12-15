# Cluster EKS da homologação, com nós gerenciados nas sub-redes privadas
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.0"

  name               = "tomcat-Cluster_eks"
  kubernetes_version = "1.36"

  # Componentes básicos do Cluster (copiados do exemplo do README oficial)
  addons = {
    coredns                = {}
    eks-pod-identity-agent = { before_compute = true }
    kube-proxy             = {}
    vpc-cni                = { before_compute = true }
  }

  # Acesso à API do cluster
  endpoint_public_access                   = true
  enable_cluster_creator_admin_permissions = true

  # Rede: saídas do módulo da VPC
  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  # Os nós (EC2) que rodam os Pods do Tomcat
  eks_managed_node_groups = {
    Geral = {
      ami_type       = "AL2023_x86_64_STANDARD"
      instance_types = ["t3.medium"]
      min_size       = 2
      max_size       = 4
      desired_size   = 2
    }
  }

  tags = {
    Projeto  = "eks-tomcat-homologacao"
    Ambiente = "Homologacao"
  }
}

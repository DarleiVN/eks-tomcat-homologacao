# Nome do cluster EKS
output "cluster_name" {
  description = "Nome do cluster EKS"
  value       = module.eks.cluster_name
}

# Comando pronto para configurar o kubectl
output "kubeconfig_command" {
  description = "Comando para apontar o kubectl para o cluster"
  value       = "aws eks update-kubeconfig --region us-east-1 --name ${module.eks.cluster_name}"
}

# Endereço do banco (o Tomcat usa no ConfigMap)
output "rds_endpoint" {
  description = "Endereco do Postgres"
  value       = aws_db_instance.postgres.address
}

# Onde está a senha gerada pelo RDS
output "rds_secret_arn" {
  description = "ARN do segredo com a senha do banco no Secrets Manager"
  value       = aws_db_instance.postgres.master_user_secret[0].secret_arn
}

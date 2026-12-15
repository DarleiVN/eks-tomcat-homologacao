#Fechadura : só aceita a porta 5432 vinda dos nós do EKS
resource "aws_security_group" "rds" {
  name        = "homolog-tomcat-rds"
  description = "Postgres: acesso so a partir dos nos do EKS"
  vpc_id      = module.vpc.vpc_id

  ingress {
    description     = "Postgres vindo dos nos do EKS"
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [module.eks.node_security_group_id]
  }

  tags = {
    Projeto  = "eks-tomcat-homologacao"
    Ambiente = "Homologacao"
  }
}


# O banco Postgres gerenciado
resource "aws_db_instance" "postgres" {
  identifier        = "homolog-tomcat-db"
  engine            = "postgres"
  engine_version    = "16"
  instance_class    = "db.t4g.micro"
  allocated_storage = 20 #GB

  db_name                     = "tomcat1_db"
  username                    = "tomcatadmin"
  manage_master_user_password = true

  db_subnet_group_name   = module.vpc.database_subnet_group_name
  vpc_security_group_ids = [aws_security_group.rds.id]

  publicly_accessible = false
  multi_az            = false
  storage_encrypted   = true

  skip_final_snapshot = true
  deletion_protection = false

  tags = {
    Projeto  = "eks-tomcat-homologacao"
    Ambiente = "Homologacao"
  }
}




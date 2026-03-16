# ==============================================================================
# Aurora Global Database Module
# Primary: Writer + Reader in primary region
# DR: Cross-region read replica (async replication)
# ==============================================================================

terraform {
  required_providers {
    aws = {
      source                = "hashicorp/aws"
      configuration_aliases = [aws, aws.dr]
    }
  }
}

# ===== Security Groups =====
resource "aws_security_group" "aurora_primary" {
  name_prefix = "${var.project_name}-aurora-primary-"
  vpc_id      = var.primary_vpc_id

  ingress {
    description     = "MySQL from app servers"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [var.primary_app_sg_id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-aurora-primary-sg"
  }
}

resource "aws_security_group" "aurora_dr" {
  provider    = aws.dr
  name_prefix = "${var.project_name}-aurora-dr-"
  vpc_id      = var.dr_vpc_id

  ingress {
    description     = "MySQL from app servers"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [var.dr_app_sg_id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-aurora-dr-sg"
  }
}

# ===== DB Subnet Groups =====
resource "aws_db_subnet_group" "primary" {
  name       = "${var.project_name}-primary-db-subnet"
  subnet_ids = var.primary_db_subnet_ids

  tags = { Name = "${var.project_name}-primary-db-subnet" }
}

resource "aws_db_subnet_group" "dr" {
  provider   = aws.dr
  name       = "${var.project_name}-dr-db-subnet"
  subnet_ids = var.dr_db_subnet_ids

  tags = { Name = "${var.project_name}-dr-db-subnet" }
}

# ===== Aurora Global Database =====
resource "aws_rds_global_cluster" "main" {
  global_cluster_identifier = "${var.project_name}-global"
  engine                    = "aurora-mysql"
  engine_version            = "8.0.mysql_aurora.3.04.0"
  database_name             = var.db_name
  storage_encrypted         = true
}

# ===== Primary Aurora Cluster =====
resource "aws_rds_cluster" "primary" {
  cluster_identifier        = "${var.project_name}-primary"
  global_cluster_identifier = aws_rds_global_cluster.main.id
  engine                    = aws_rds_global_cluster.main.engine
  engine_version            = aws_rds_global_cluster.main.engine_version
  database_name             = var.db_name
  master_username           = var.db_username
  master_password           = var.db_password
  db_subnet_group_name      = aws_db_subnet_group.primary.name
  vpc_security_group_ids    = [aws_security_group.aurora_primary.id]

  backup_retention_period   = 7
  preferred_backup_window   = "03:00-04:00"
  skip_final_snapshot       = true

  tags = {
    Name = "${var.project_name}-primary-cluster"
    Role = "primary"
  }
}

# Primary Writer Instance
resource "aws_rds_cluster_instance" "primary_writer" {
  identifier           = "${var.project_name}-primary-writer"
  cluster_identifier   = aws_rds_cluster.primary.id
  instance_class       = var.instance_class
  engine               = aws_rds_cluster.primary.engine
  engine_version       = aws_rds_cluster.primary.engine_version
  db_subnet_group_name = aws_db_subnet_group.primary.name

  tags = {
    Name = "${var.project_name}-primary-writer"
    Role = "writer"
  }
}

# Primary Reader Instance (Aurora Replica in same region)
resource "aws_rds_cluster_instance" "primary_reader" {
  identifier           = "${var.project_name}-primary-reader"
  cluster_identifier   = aws_rds_cluster.primary.id
  instance_class       = var.instance_class
  engine               = aws_rds_cluster.primary.engine
  engine_version       = aws_rds_cluster.primary.engine_version
  db_subnet_group_name = aws_db_subnet_group.primary.name

  tags = {
    Name = "${var.project_name}-primary-reader"
    Role = "reader"
  }
}

# ===== DR Aurora Cluster (Cross-Region Replica) =====
resource "aws_rds_cluster" "dr" {
  provider                  = aws.dr
  cluster_identifier        = "${var.project_name}-dr"
  global_cluster_identifier = aws_rds_global_cluster.main.id
  engine                    = aws_rds_global_cluster.main.engine
  engine_version            = aws_rds_global_cluster.main.engine_version
  db_subnet_group_name      = aws_db_subnet_group.dr.name
  vpc_security_group_ids    = [aws_security_group.aurora_dr.id]

  backup_retention_period = 7
  skip_final_snapshot     = true

  tags = {
    Name = "${var.project_name}-dr-cluster"
    Role = "secondary"
  }

  depends_on = [aws_rds_cluster_instance.primary_writer]
}

# DR Reader Instance
resource "aws_rds_cluster_instance" "dr_reader" {
  provider             = aws.dr
  identifier           = "${var.project_name}-dr-reader"
  cluster_identifier   = aws_rds_cluster.dr.id
  instance_class       = var.instance_class
  engine               = aws_rds_cluster.dr.engine
  engine_version       = aws_rds_cluster.dr.engine_version
  db_subnet_group_name = aws_db_subnet_group.dr.name

  tags = {
    Name = "${var.project_name}-dr-reader"
    Role = "dr-reader"
  }
}

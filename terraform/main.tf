# ==============================================================================
# AWS Pilot Light DR - Main Configuration
# Architecture: Route 53 -> ALB -> Frontend ASG -> App ASG -> Aurora Global DB
# ==============================================================================

# ===== Data Sources =====
data "aws_ami" "amazon_linux_primary" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

data "aws_ami" "amazon_linux_dr" {
  provider    = aws.dr
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# ==============================================================================
# PRIMARY REGION
# ==============================================================================

# ===== VPC - Primary =====
module "vpc_primary" {
  source = "./modules/vpc"

  project_name = var.project_name
  environment  = "primary"
  vpc_cidr     = var.primary_vpc_cidr
  azs          = ["${var.primary_region}a", "${var.primary_region}b"]
  public_subnet_cidrs  = ["10.0.1.0/24", "10.0.2.0/24"]
  private_subnet_cidrs = ["10.0.10.0/24", "10.0.20.0/24"]
  db_subnet_cidrs      = ["10.0.100.0/24", "10.0.200.0/24"]
}

# ===== ALB - Primary =====
module "alb_primary" {
  source = "./modules/alb"

  project_name    = var.project_name
  environment     = "primary"
  vpc_id          = module.vpc_primary.vpc_id
  public_subnets  = module.vpc_primary.public_subnet_ids
  certificate_arn = ""  # Add ACM cert ARN for HTTPS
}

# ===== Frontend ASG - Primary =====
module "frontend_asg_primary" {
  source = "./modules/asg"

  project_name     = var.project_name
  environment      = "primary"
  tier             = "frontend"
  vpc_id           = module.vpc_primary.vpc_id
  subnet_ids       = module.vpc_primary.private_subnet_ids
  ami_id           = data.aws_ami.amazon_linux_primary.id
  instance_type    = var.instance_type
  key_name         = var.key_name
  min_size         = var.frontend_min_primary
  max_size         = var.frontend_max_primary
  desired_capacity = var.frontend_min_primary
  target_group_arns = [module.alb_primary.frontend_target_group_arn]
  alb_sg_id        = module.alb_primary.alb_security_group_id
  user_data        = templatefile("${path.module}/../scripts/userdata-frontend.sh", {
    app_port = 80
  })
}

# ===== App Server ASG - Primary =====
module "app_asg_primary" {
  source = "./modules/asg"

  project_name     = var.project_name
  environment      = "primary"
  tier             = "app"
  vpc_id           = module.vpc_primary.vpc_id
  subnet_ids       = module.vpc_primary.private_subnet_ids
  ami_id           = data.aws_ami.amazon_linux_primary.id
  instance_type    = var.instance_type
  key_name         = var.key_name
  min_size         = var.app_min_primary
  max_size         = var.app_max_primary
  desired_capacity = var.app_min_primary
  target_group_arns = [module.alb_primary.app_target_group_arn]
  alb_sg_id        = module.frontend_asg_primary.security_group_id
  user_data        = templatefile("${path.module}/../scripts/userdata-backend.sh", {
    db_host     = module.aurora_global.primary_endpoint
    db_name     = var.db_name
    db_user     = var.db_username
    db_password = var.db_password
    app_port    = 3000
  })
}

# ===== Aurora Global Database =====
module "aurora_global" {
  source = "./modules/aurora"

  providers = {
    aws    = aws
    aws.dr = aws.dr
  }

  project_name      = var.project_name
  db_name           = var.db_name
  db_username       = var.db_username
  db_password       = var.db_password
  instance_class    = var.db_instance_class

  primary_vpc_id         = module.vpc_primary.vpc_id
  primary_db_subnet_ids  = module.vpc_primary.db_subnet_ids
  primary_app_sg_id      = module.app_asg_primary.security_group_id

  dr_vpc_id              = module.vpc_dr.vpc_id
  dr_db_subnet_ids       = module.vpc_dr.db_subnet_ids
  dr_app_sg_id           = module.app_asg_dr.security_group_id
}

# ==============================================================================
# DR REGION (Pilot Light - No instances running, infrastructure pre-configured)
# ==============================================================================

# ===== VPC - DR =====
module "vpc_dr" {
  source = "./modules/vpc"

  providers = {
    aws = aws.dr
  }

  project_name = var.project_name
  environment  = "dr"
  vpc_cidr     = var.dr_vpc_cidr
  azs          = ["${var.dr_region}a", "${var.dr_region}b"]
  public_subnet_cidrs  = ["10.1.1.0/24", "10.1.2.0/24"]
  private_subnet_cidrs = ["10.1.10.0/24", "10.1.20.0/24"]
  db_subnet_cidrs      = ["10.1.100.0/24", "10.1.200.0/24"]
}

# ===== ALB - DR =====
module "alb_dr" {
  source = "./modules/alb"

  providers = {
    aws = aws.dr
  }

  project_name    = var.project_name
  environment     = "dr"
  vpc_id          = module.vpc_dr.vpc_id
  public_subnets  = module.vpc_dr.public_subnet_ids
  certificate_arn = ""
}

# ===== Frontend ASG - DR (min=0, Pilot Light) =====
module "frontend_asg_dr" {
  source = "./modules/asg"

  providers = {
    aws = aws.dr
  }

  project_name     = var.project_name
  environment      = "dr"
  tier             = "frontend"
  vpc_id           = module.vpc_dr.vpc_id
  subnet_ids       = module.vpc_dr.private_subnet_ids
  ami_id           = data.aws_ami.amazon_linux_dr.id
  instance_type    = var.instance_type
  key_name         = var.key_name
  min_size         = var.frontend_min_dr   # 0 for pilot light
  max_size         = var.frontend_max_dr
  desired_capacity = var.frontend_min_dr   # 0 for pilot light
  target_group_arns = [module.alb_dr.frontend_target_group_arn]
  alb_sg_id        = module.alb_dr.alb_security_group_id
  user_data        = templatefile("${path.module}/../scripts/userdata-frontend.sh", {
    app_port = 80
  })
}

# ===== App Server ASG - DR (min=0, Pilot Light) =====
module "app_asg_dr" {
  source = "./modules/asg"

  providers = {
    aws = aws.dr
  }

  project_name     = var.project_name
  environment      = "dr"
  tier             = "app"
  vpc_id           = module.vpc_dr.vpc_id
  subnet_ids       = module.vpc_dr.private_subnet_ids
  ami_id           = data.aws_ami.amazon_linux_dr.id
  instance_type    = var.instance_type
  key_name         = var.key_name
  min_size         = var.app_min_dr   # 0 for pilot light
  max_size         = var.app_max_dr
  desired_capacity = var.app_min_dr   # 0 for pilot light
  target_group_arns = [module.alb_dr.app_target_group_arn]
  alb_sg_id        = module.frontend_asg_dr.security_group_id
  user_data        = templatefile("${path.module}/../scripts/userdata-backend.sh", {
    db_host     = module.aurora_global.dr_reader_endpoint
    db_name     = var.db_name
    db_user     = var.db_username
    db_password = var.db_password
    app_port    = 3000
  })
}

# ==============================================================================
# ROUTE 53 FAILOVER ROUTING
# ==============================================================================

module "route53" {
  source = "./modules/route53"
  count  = var.domain_name != "" ? 1 : 0

  domain_name    = var.domain_name
  hosted_zone_id = var.hosted_zone_id

  primary_alb_dns    = module.alb_primary.alb_dns_name
  primary_alb_zone   = module.alb_primary.alb_zone_id
  dr_alb_dns         = module.alb_dr.alb_dns_name
  dr_alb_zone        = module.alb_dr.alb_zone_id
}

# ===== General =====
variable "project_name" {
  description = "Project name used for resource naming"
  type        = string
  default     = "pilot-light-dr"
}

variable "primary_region" {
  description = "Primary AWS region"
  type        = string
  default     = "us-east-1"
}

variable "dr_region" {
  description = "Disaster Recovery AWS region"
  type        = string
  default     = "us-west-2"
}

# ===== Networking =====
variable "primary_vpc_cidr" {
  description = "CIDR block for primary VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "dr_vpc_cidr" {
  description = "CIDR block for DR VPC"
  type        = string
  default     = "10.1.0.0/16"
}

# ===== Compute =====
variable "instance_type" {
  description = "EC2 instance type for frontend and app servers"
  type        = string
  default     = "t3.micro"
}

variable "key_name" {
  description = "SSH key pair name (must exist in both regions)"
  type        = string
  default     = ""
}

# ===== Auto Scaling - Primary =====
variable "frontend_min_primary" {
  description = "Min frontend instances in primary region"
  type        = number
  default     = 2
}

variable "frontend_max_primary" {
  description = "Max frontend instances in primary region"
  type        = number
  default     = 4
}

variable "app_min_primary" {
  description = "Min app server instances in primary region"
  type        = number
  default     = 2
}

variable "app_max_primary" {
  description = "Max app server instances in primary region"
  type        = number
  default     = 4
}

# ===== Auto Scaling - DR (Pilot Light = 0 running) =====
variable "frontend_min_dr" {
  description = "Min frontend instances in DR region (0 for pilot light)"
  type        = number
  default     = 0
}

variable "frontend_max_dr" {
  description = "Max frontend instances in DR region"
  type        = number
  default     = 4
}

variable "app_min_dr" {
  description = "Min app server instances in DR region (0 for pilot light)"
  type        = number
  default     = 0
}

variable "app_max_dr" {
  description = "Max app server instances in DR region"
  type        = number
  default     = 4
}

# ===== Database =====
variable "db_instance_class" {
  description = "Aurora instance class"
  type        = string
  default     = "db.t3.medium"
}

variable "db_name" {
  description = "Database name"
  type        = string
  default     = "appdb"
}

variable "db_username" {
  description = "Database master username"
  type        = string
  default     = "admin"
}

variable "db_password" {
  description = "Database master password"
  type        = string
  sensitive   = true
}

# ===== Route 53 =====
variable "domain_name" {
  description = "Domain name for Route 53 (leave empty to skip Route 53 setup)"
  type        = string
  default     = ""
}

variable "hosted_zone_id" {
  description = "Route 53 hosted zone ID (required if domain_name is set)"
  type        = string
  default     = ""
}

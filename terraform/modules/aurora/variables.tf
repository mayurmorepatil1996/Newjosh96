variable "project_name" { type = string }
variable "db_name" { type = string }
variable "db_username" { type = string }
variable "db_password" { type = string; sensitive = true }
variable "instance_class" { type = string }
variable "primary_vpc_id" { type = string }
variable "primary_db_subnet_ids" { type = list(string) }
variable "primary_app_sg_id" { type = string }
variable "dr_vpc_id" { type = string }
variable "dr_db_subnet_ids" { type = list(string) }
variable "dr_app_sg_id" { type = string }

# ===== Primary Region Outputs =====
output "primary_alb_dns" {
  description = "Primary ALB DNS name - access the application here"
  value       = module.alb_primary.alb_dns_name
}

output "primary_vpc_id" {
  description = "Primary VPC ID"
  value       = module.vpc_primary.vpc_id
}

# ===== DR Region Outputs =====
output "dr_alb_dns" {
  description = "DR ALB DNS name"
  value       = module.alb_dr.alb_dns_name
}

output "dr_vpc_id" {
  description = "DR VPC ID"
  value       = module.vpc_dr.vpc_id
}

# ===== Database Outputs =====
output "aurora_primary_endpoint" {
  description = "Aurora primary cluster writer endpoint"
  value       = module.aurora_global.primary_endpoint
}

output "aurora_primary_reader_endpoint" {
  description = "Aurora primary cluster reader endpoint"
  value       = module.aurora_global.primary_reader_endpoint
}

output "aurora_dr_reader_endpoint" {
  description = "Aurora DR cluster reader endpoint"
  value       = module.aurora_global.dr_reader_endpoint
}

# ===== Route 53 =====
output "application_url" {
  description = "Application URL (Route 53 domain or primary ALB)"
  value       = var.domain_name != "" ? "https://${var.domain_name}" : "http://${module.alb_primary.alb_dns_name}"
}

# ===== Quick Access =====
output "quick_start" {
  description = "Quick start information"
  value = <<-EOT

    ====================================================
    DEPLOYMENT COMPLETE!
    ====================================================

    Application URL:  http://${module.alb_primary.alb_dns_name}
    Primary Region:   ${var.primary_region}
    DR Region:        ${var.dr_region}

    Primary:  2 Frontend + 2 App servers running
    DR:       0 instances (Pilot Light - ready to scale)

    Aurora Primary: ${module.aurora_global.primary_endpoint}
    Aurora DR:      ${module.aurora_global.dr_reader_endpoint}

    To trigger DR failover, run:
      ./scripts/failover.sh

    To destroy all resources:
      terraform destroy
    ====================================================
  EOT
}

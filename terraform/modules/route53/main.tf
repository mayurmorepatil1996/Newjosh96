# ==============================================================================
# Route 53 Failover Routing
# Primary: Active - routes to primary ALB
# Secondary: Passive - routes to DR ALB (activated on primary failure)
# ==============================================================================

# ===== Health Check for Primary ALB =====
resource "aws_route53_health_check" "primary" {
  fqdn              = var.primary_alb_dns
  port              = 80
  type              = "HTTP"
  resource_path     = "/api/health"
  failure_threshold = 3
  request_interval  = 30

  tags = {
    Name = "primary-alb-health-check"
  }
}

# ===== Failover Record - Primary =====
resource "aws_route53_record" "primary" {
  zone_id = var.hosted_zone_id
  name    = var.domain_name
  type    = "A"

  failover_routing_policy {
    type = "PRIMARY"
  }

  set_identifier  = "primary"
  health_check_id = aws_route53_health_check.primary.id

  alias {
    name                   = var.primary_alb_dns
    zone_id                = var.primary_alb_zone
    evaluate_target_health = true
  }
}

# ===== Failover Record - Secondary (DR) =====
resource "aws_route53_record" "secondary" {
  zone_id = var.hosted_zone_id
  name    = var.domain_name
  type    = "A"

  failover_routing_policy {
    type = "SECONDARY"
  }

  set_identifier = "secondary"

  alias {
    name                   = var.dr_alb_dns
    zone_id                = var.dr_alb_zone
    evaluate_target_health = true
  }
}

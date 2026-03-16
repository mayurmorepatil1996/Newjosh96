# ==============================================================================
# ASG Module - Auto Scaling Group for Frontend or App tier
# ==============================================================================

# ===== Security Group =====
resource "aws_security_group" "instance" {
  name_prefix = "${var.project_name}-${var.environment}-${var.tier}-"
  vpc_id      = var.vpc_id

  # Allow traffic from ALB (frontend) or from frontend SG (app tier)
  ingress {
    description     = "Traffic from upstream tier"
    from_port       = var.tier == "frontend" ? 80 : 3000
    to_port         = var.tier == "frontend" ? 80 : 3000
    protocol        = "tcp"
    security_groups = [var.alb_sg_id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-${var.tier}-sg"
  }

  lifecycle {
    create_before_destroy = true
  }
}

# ===== Launch Template =====
resource "aws_launch_template" "main" {
  name_prefix   = "${var.project_name}-${var.environment}-${var.tier}-"
  image_id      = var.ami_id
  instance_type = var.instance_type
  key_name      = var.key_name != "" ? var.key_name : null

  user_data = base64encode(var.user_data)

  vpc_security_group_ids = [aws_security_group.instance.id]

  iam_instance_profile {
    arn = aws_iam_instance_profile.main.arn
  }

  monitoring {
    enabled = true
  }

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name = "${var.project_name}-${var.environment}-${var.tier}"
      Tier = var.tier
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}

# ===== IAM Role for EC2 =====
resource "aws_iam_role" "instance" {
  name_prefix = "${var.project_name}-${var.environment}-${var.tier}-"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "ec2.amazonaws.com"
      }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.instance.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy_attachment" "cloudwatch" {
  role       = aws_iam_role.instance.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

resource "aws_iam_instance_profile" "main" {
  name_prefix = "${var.project_name}-${var.environment}-${var.tier}-"
  role        = aws_iam_role.instance.name
}

# ===== Auto Scaling Group =====
resource "aws_autoscaling_group" "main" {
  name_prefix         = "${var.project_name}-${var.environment}-${var.tier}-"
  vpc_zone_identifier = var.subnet_ids
  min_size            = var.min_size
  max_size            = var.max_size
  desired_capacity    = var.desired_capacity
  target_group_arns   = var.target_group_arns

  health_check_type         = "ELB"
  health_check_grace_period = 300

  launch_template {
    id      = aws_launch_template.main.id
    version = "$Latest"
  }

  tag {
    key                 = "Name"
    value               = "${var.project_name}-${var.environment}-${var.tier}"
    propagate_at_launch = true
  }

  lifecycle {
    create_before_destroy = true
  }
}

# ===== Scaling Policy - Target Tracking (CPU) =====
resource "aws_autoscaling_policy" "cpu" {
  count                  = var.min_size > 0 ? 1 : 0  # Only for active ASGs
  name                   = "${var.project_name}-${var.environment}-${var.tier}-cpu"
  autoscaling_group_name = aws_autoscaling_group.main.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = 70.0
  }
}

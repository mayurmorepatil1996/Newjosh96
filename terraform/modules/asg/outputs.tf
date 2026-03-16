output "asg_name" { value = aws_autoscaling_group.main.name }
output "security_group_id" { value = aws_security_group.instance.id }

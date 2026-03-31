output "alb_dns_name" {
  description = "DNS name of the Application Load Balancer"
  value       = aws_lb.main.dns_name
}

output "alb_arn" {
  value = aws_lb.main.arn
}

output "target_group_arn" {
  value = aws_lb_target_group.app.arn
}

output "asg_name" {
  value = aws_autoscaling_group.app.name
}

output "ecr_repository_url" {
  description = "ECR repository URL for pushing/pulling app images"
  value       = aws_ecr_repository.app.repository_url
}

output "launch_template_id" {
  value = aws_launch_template.app.id
}

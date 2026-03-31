output "monitoring_instance_id" {
  value = aws_instance.monitoring.id
}

output "monitoring_public_ip" {
  value = aws_eip.monitoring.public_ip
}

output "monitoring_private_ip" {
  value = aws_instance.monitoring.private_ip
}

output "prometheus_url" {
  value = "http://${aws_eip.monitoring.public_ip}:9090"
}

output "grafana_url" {
  value = "http://${aws_eip.monitoring.public_ip}:3000"
}

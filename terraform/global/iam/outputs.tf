output "oidc_provider_arn" {
  description = "ARN of the GitHub Actions OIDC provider"
  value       = aws_iam_openid_connect_provider.github_actions.arn
}

output "github_actions_dev_role_arn" {
  description = "ARN of the IAM role assumed by GitHub Actions for dev deployments"
  value       = aws_iam_role.github_actions_dev.arn
}

output "github_actions_prod_role_arn" {
  description = "ARN of the IAM role assumed by GitHub Actions for prod deployments"
  value       = aws_iam_role.github_actions_prod.arn
}

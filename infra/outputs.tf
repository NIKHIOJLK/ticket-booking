output "app_url" {
  description = "The live site (after the first deploy)."
  value       = "https://${aws_cloudfront_distribution.main.domain_name}"
}

output "deploy_role_arn" {
  description = "Save as the GitHub repository variable AWS_DEPLOY_ROLE_ARN."
  value       = aws_iam_role.deploy.arn
}

output "instance_id" {
  value = aws_instance.app.id
}

output "shell_command" {
  description = "Open a shell on the server (needs the Session Manager plugin)."
  value       = "aws ssm start-session --region ${var.region} --target ${aws_instance.app.id}"
}

output "dashboard_tunnel_command" {
  description = "Then open http://localhost:3000 for the Conveyor dashboard."
  value       = "aws ssm start-session --region ${var.region} --target ${aws_instance.app.id} --document-name AWS-StartPortForwardingSession --parameters portNumber=3000,localPortNumber=3000"
}

output "database_endpoint" {
  value = aws_db_instance.main.address
}

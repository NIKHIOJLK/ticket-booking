# Application settings and secrets in SSM Parameter Store, under /<project>/.
# deploy.sh on the instance turns every parameter into an environment variable,
# so the name of each parameter is the variable name the app reads.

resource "random_password" "jwt" {
  length  = 64
  special = false
}

resource "random_password" "tasks" {
  length  = 48
  special = false
}

locals {
  settings = {
    DB_HOST      = aws_db_instance.main.address
    DB_NAME      = aws_db_instance.main.db_name
    DB_USERNAME  = aws_db_instance.main.username
    FRONTEND_URL = "https://${aws_cloudfront_distribution.main.domain_name}"
    ADMIN_EMAILS = var.admin_emails
  }
}

resource "aws_ssm_parameter" "setting" {
  for_each = local.settings
  name     = "${local.param_path}/${each.key}"
  type     = "String"
  value    = each.value
}

resource "aws_ssm_parameter" "db_password" {
  name  = "${local.param_path}/DB_PASSWORD"
  type  = "SecureString"
  value = random_password.db.result
}

resource "aws_ssm_parameter" "jwt_secret" {
  name  = "${local.param_path}/JWT_SECRET"
  type  = "SecureString"
  value = random_password.jwt.result
}

resource "aws_ssm_parameter" "tasks_secret" {
  name  = "${local.param_path}/TASKS_SECRET"
  type  = "SecureString"
  value = random_password.tasks.result
}

# Emails start in "outbox" mode. To send real email, set MAIL_MODE to smtp and add
# SMTP_USERNAME / SMTP_PASSWORD / MAIL_FROM with the AWS CLI (see docs). Terraform
# won't undo that change, and the SMTP password never enters Terraform state.
resource "aws_ssm_parameter" "mail_mode" {
  name  = "${local.param_path}/MAIL_MODE"
  type  = "String"
  value = "outbox"

  lifecycle {
    ignore_changes = [value]
  }
}

# Everything the GitHub deploy workflow needs, in one place, so the repository
# only stores the role ARN.
resource "aws_ssm_parameter" "deploy_config" {
  name = "/${var.project}-deploy/config"
  type = "String"
  value = jsonencode({
    region          = var.region
    api_repo        = aws_ecr_repository.repo["api"].repository_url
    conveyor_repo   = aws_ecr_repository.repo["conveyor"].repository_url
    web_bucket      = aws_s3_bucket.frontend.bucket
    artifact_bucket = aws_s3_bucket.artifacts.bucket
    distribution_id = aws_cloudfront_distribution.main.id
    instance_id     = aws_instance.app.id
    app_url         = "https://${aws_cloudfront_distribution.main.domain_name}"
  })
}

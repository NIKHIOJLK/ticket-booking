variable "region" {
  description = "AWS region. Mumbai is closest to Indian users."
  type        = string
  default     = "ap-south-1"
}

variable "project" {
  description = "Name prefix for every resource."
  type        = string
  default     = "ticket-booking"
}

variable "github_repo" {
  description = "owner/name of the GitHub repository allowed to deploy."
  type        = string
  default     = "NIKHIOJLK/ticket-booking"
}

variable "alert_email" {
  description = "Email for alarms and budget warnings (confirm the subscription email AWS sends)."
  type        = string
}

variable "admin_emails" {
  description = "Comma-separated emails that get admin rights in the app (create events, check in)."
  type        = string

  validation {
    condition     = length(trimspace(var.admin_emails)) > 0
    error_message = "Set admin_emails to at least your own email."
  }
}

variable "instance_type" {
  description = "EC2 size. t3.small (2 GB) fits the Spring Boot API plus the Conveyor worker and dashboard."
  type        = string
  default     = "t3.small"
}

variable "db_instance_class" {
  type    = string
  default = "db.t4g.micro"
}

variable "monthly_budget_usd" {
  description = "Email a warning when the forecast passes 80% of this, and again past 100%."
  type        = number
  default     = 50
}

variable "create_github_oidc_provider" {
  description = "Set false if this AWS account already has the token.actions.githubusercontent.com OIDC provider."
  type        = bool
  default     = true
}

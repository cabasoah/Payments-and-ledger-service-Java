variable "subscription_id" {
  description = "Azure subscription to deploy into (az account show --query id -o tsv)."
  type        = string
}

variable "location" {
  description = "Azure region."
  type        = string
  default     = "canadacentral"
}

variable "name" {
  description = "Name prefix for all resources (lowercase letters, digits and hyphens)."
  type        = string
  default     = "payments-ledger"
}

variable "image" {
  description = "Container image without the tag, e.g. ghcr.io/<github-owner>/payments-ledger. The package must be public."
  type        = string
}

variable "image_tag" {
  description = "Image tag to run (azure-deploy.sh passes the git SHA)."
  type        = string
  default     = "latest"
}

variable "alert_email" {
  description = "Email address that receives budget alerts."
  type        = string
}

variable "create_budget" {
  description = "Create the resource-group budget alert. Set to false if your subscription type doesn't support budgets."
  type        = bool
  default     = true
}

variable "monthly_budget" {
  description = "Monthly budget, in your billing account's currency. Alerts at 80% forecast and 100% actual."
  type        = number
  default     = 5
}

terraform {
  required_version = ">= 1.6"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # Local state, like the AWS setup (see docs/DECISIONS.md). It holds the DB
  # password in plaintext, so it is git-ignored.
}

provider "azurerm" {
  subscription_id = var.subscription_id

  # Register only what this setup uses, instead of the provider's long default
  # list (slow on a new subscription).
  resource_provider_registrations = "none"
  resource_providers_to_register = [
    "Microsoft.App",
    "Microsoft.Consumption",
    "Microsoft.DBforPostgreSQL",
    "Microsoft.OperationalInsights",
  ]

  features {}
}

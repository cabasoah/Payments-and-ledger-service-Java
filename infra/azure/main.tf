# Everything lives in one resource group, so it can also be deleted in one go
# (az group delete) if the Terraform state is ever lost.

resource "azurerm_resource_group" "main" {
  name     = "${var.name}-rg"
  location = var.location

  tags = {
    project    = "payments-ledger"
    managed-by = "terraform"
  }
}

# Postgres server names are global DNS names, so they need a unique suffix.
resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
}

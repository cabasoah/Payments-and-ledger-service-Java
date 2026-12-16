# Azure Database for PostgreSQL Flexible Server on B1MS with 32 GB: the size
# the Azure free account covers for 12 months (new accounts only).

resource "random_password" "db" {
  length      = 32
  special     = false
  min_upper   = 2
  min_lower   = 2
  min_numeric = 2
}

resource "azurerm_postgresql_flexible_server" "db" {
  name                = "${var.name}-db-${random_string.suffix.result}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  version             = "16"

  sku_name          = "B_Standard_B1ms"
  storage_mb        = 32768
  auto_grow_enabled = false

  backup_retention_days        = 7
  geo_redundant_backup_enabled = false

  administrator_login    = "payments_admin"
  administrator_password = random_password.db.result

  # Reachable over the internet, but the firewall below only admits Azure
  # services, TLS is required and the password is 32 random characters.
  # See docs/DECISIONS.md for why this isn't VNet-integrated.
  public_network_access_enabled = true

  tags = azurerm_resource_group.main.tags

  lifecycle {
    # Azure picks an availability zone at creation; don't fight it later.
    ignore_changes = [zone]
  }
}

resource "azurerm_postgresql_flexible_server_configuration" "require_tls" {
  name      = "require_secure_transport"
  server_id = azurerm_postgresql_flexible_server.db.id
  value     = "on"
}

resource "azurerm_postgresql_flexible_server_database" "payments" {
  name      = "payments"
  server_id = azurerm_postgresql_flexible_server.db.id
  charset   = "UTF8"
  collation = "en_US.utf8"
}

# 0.0.0.0 - 0.0.0.0 is Azure's special rule for "allow Azure services". The
# Container Apps consumption plan has no fixed outbound IP to allow instead.
resource "azurerm_postgresql_flexible_server_firewall_rule" "azure_services" {
  name             = "allow-azure-services"
  server_id        = azurerm_postgresql_flexible_server.db.id
  start_ip_address = "0.0.0.0"
  end_ip_address   = "0.0.0.0"
}

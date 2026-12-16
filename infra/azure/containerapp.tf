# One container app on the Consumption plan. It scales to zero when idle, so it
# only uses the monthly free grant while it is serving requests, and it never
# runs more than one replica.

resource "azurerm_log_analytics_workspace" "logs" {
  name                = "${var.name}-logs"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = "PerGB2018"
  retention_in_days   = 30

  # Stop ingesting for the day after 0.1 GB, well inside the free allowance.
  daily_quota_gb = 0.1

  tags = azurerm_resource_group.main.tags
}

resource "azurerm_container_app_environment" "env" {
  name                       = "${var.name}-env"
  resource_group_name        = azurerm_resource_group.main.name
  location                   = azurerm_resource_group.main.location
  log_analytics_workspace_id = azurerm_log_analytics_workspace.logs.id

  tags = azurerm_resource_group.main.tags
}

locals {
  db_url = "jdbc:postgresql://${azurerm_postgresql_flexible_server.db.fqdn}:5432/${azurerm_postgresql_flexible_server_database.payments.name}?sslmode=require"
}

resource "azurerm_container_app" "app" {
  name                         = var.name
  resource_group_name          = azurerm_resource_group.main.name
  container_app_environment_id = azurerm_container_app_environment.env.id
  revision_mode                = "Single"

  secret {
    name  = "db-password"
    value = random_password.db.result
  }

  # HTTPS on <name>.<random>.<region>.azurecontainerapps.io, with a managed
  # certificate. Plain HTTP is redirected.
  ingress {
    external_enabled = true
    target_port      = 8080
    transport        = "auto"

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  template {
    min_replicas = 0
    max_replicas = 1

    container {
      name   = "app"
      image  = "${var.image}:${var.image_tag}"
      cpu    = 0.5
      memory = "1Gi"

      env {
        name  = "DB_URL"
        value = local.db_url
      }
      env {
        name  = "DB_USER"
        value = azurerm_postgresql_flexible_server.db.administrator_login
      }
      env {
        name        = "DB_PASSWORD"
        secret_name = "db-password"
      }

      # A cold JVM on half a vCPU (plus Flyway) can take a while; allow up to
      # 30 x 10 s before the replica is considered failed.
      startup_probe {
        transport               = "HTTP"
        port                    = 8080
        path                    = "/actuator/health"
        interval_seconds        = 10
        timeout                 = 5
        failure_count_threshold = 30
      }

      liveness_probe {
        transport               = "HTTP"
        port                    = 8080
        path                    = "/actuator/health"
        interval_seconds        = 30
        timeout                 = 5
        failure_count_threshold = 3
      }
    }
  }

  tags = azurerm_resource_group.main.tags

  depends_on = [
    azurerm_postgresql_flexible_server_firewall_rule.azure_services,
    azurerm_postgresql_flexible_server_configuration.require_tls,
  ]
}

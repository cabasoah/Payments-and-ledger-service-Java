output "app_url" {
  description = "Public HTTPS URL of the app."
  value       = "https://${azurerm_container_app.app.ingress[0].fqdn}"
}

output "postgres_fqdn" {
  description = "Postgres host name (only Azure services can connect)."
  value       = azurerm_postgresql_flexible_server.db.fqdn
}

output "resource_group" {
  value = azurerm_resource_group.main.name
}

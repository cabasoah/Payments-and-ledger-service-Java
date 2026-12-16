# Emails a warning when spend in the resource group is forecast to pass 80% of
# the budget, and again when actual spend passes 100%. It only alerts; it does
# not stop anything. Mostly a "you forgot to run teardown" alarm.

resource "azurerm_consumption_budget_resource_group" "monthly" {
  count = var.create_budget ? 1 : 0

  name              = "${var.name}-monthly"
  resource_group_id = azurerm_resource_group.main.id
  amount            = var.monthly_budget
  time_grain        = "Monthly"

  time_period {
    # Budgets must start on the first of a month.
    start_date = formatdate("YYYY-MM-01'T'00:00:00Z", timestamp())
  }

  notification {
    enabled        = true
    operator       = "GreaterThan"
    threshold      = 80
    threshold_type = "Forecasted"
    contact_emails = [var.alert_email]
  }

  notification {
    enabled        = true
    operator       = "GreaterThan"
    threshold      = 100
    threshold_type = "Actual"
    contact_emails = [var.alert_email]
  }

  lifecycle {
    # timestamp() changes on every run; keep the original start date.
    ignore_changes = [time_period]
  }
}

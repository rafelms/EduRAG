# Alarme de gastos da conta. Criado no console na aula 0011 e trazido para o
# Terraform por import na aula 0014. Fica neste root module (state próprio,
# key conta/terraform.tfstate) para o destroy de cada sessão em infra/ não
# apagá-lo.
resource "aws_budgets_budget" "mensal" {
  name              = "edurag-mensal"
  budget_type       = "COST"
  limit_amount      = "15.0"
  limit_unit        = "USD"
  metrics           = ["UnblendedCost"]
  time_unit         = "MONTHLY"
  time_period_start = "2026-11-01_00:00"

  # Mede o gasto antes do crédito promocional: sem este filtro, o crédito
  # zera o custo e o alarme nunca dispara.
  filter_expression {
    not {
      dimensions {
        key    = "RECORD_TYPE"
        values = ["Credit", "Refund"]
      }
    }
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    notification_type          = "ACTUAL"
    threshold                  = 85
    threshold_type             = "PERCENTAGE"
    subscriber_email_addresses = [var.email_alerta]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    notification_type          = "ACTUAL"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    subscriber_email_addresses = [var.email_alerta]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    notification_type          = "FORECASTED"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    subscriber_email_addresses = [var.email_alerta]
  }

  # O destroy que alcançar este recurso falha, em vez de apagar o alarme.
  lifecycle {
    prevent_destroy = true
  }
}

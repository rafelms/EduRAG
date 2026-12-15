# E-mail que recebe os alertas do Budget. O valor fica no terraform.tfvars
# (ignorado pelo git), para não publicar o e-mail no repositório público.
# Sem sensitive: o e-mail não é segredo, e o plan precisa mostrar as notificações.
variable "email_alerta" {
  type        = string
  description = "E-mail que recebe os alertas do Budget edurag-mensal"
}

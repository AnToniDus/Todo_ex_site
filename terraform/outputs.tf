output "app_url" {
  description = "Application URL (works after NS records are set at the registrar)"
  value       = "http://${var.domain_name}"
}

output "alb_url" {
  description = "Direct ALB URL (works right after apply)"
  value       = "http://${aws_lb.this.dns_name}"
}

output "name_servers" {
  description = "Put these NS records into the domain settings at the registrar"
  value       = aws_route53_zone.this.name_servers
}

output "ecr_repository_url" {
  value = aws_ecr_repository.app.repository_url
}

output "image_tag" {
  value = local.image_tag
}

output "asg_name" {
  value = aws_autoscaling_group.app.name
}

output "target_group_arn" {
  value = aws_lb_target_group.app.arn
}

output "agent_profile_setup" {
  description = "Commands that configure the AWS CLI profile for the AI agent without printing the secret"
  value       = <<-EOT
    aws configure set aws_access_key_id (terraform output -raw agent_access_key_id) --profile todoai-agent
    aws configure set aws_secret_access_key (terraform output -raw agent_secret_access_key) --profile todoai-agent
    aws configure set region ${var.region} --profile todoai-agent
  EOT
}

output "agent_access_key_id" {
  value     = aws_iam_access_key.agent.id
  sensitive = true
}

output "agent_secret_access_key" {
  value     = aws_iam_access_key.agent.secret
  sensitive = true
}

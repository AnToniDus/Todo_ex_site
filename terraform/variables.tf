variable "project" {
  description = "Name prefix for all resources"
  type        = string
  default     = "todoai"
}

variable "region" {
  description = "AWS region"
  type        = string
  default     = "eu-north-1"
}

variable "aws_profile" {
  description = "AWS CLI profile used by Terraform and by the image build script"
  type        = string
  default     = "default"
}

variable "domain_name" {
  description = "Domain for the public Route53 hosted zone (NS records must be set at the registrar)"
  type        = string
  default     = "testitsteptest.pp.ua"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.20.0.0/16"
}

variable "instance_type" {
  description = "EC2 instance type for the Auto Scaling Group"
  type        = string
  default     = "t3.micro"
}

variable "asg_min_size" {
  type    = number
  default = 2
}

variable "asg_max_size" {
  type    = number
  default = 4
}

variable "asg_desired_capacity" {
  type    = number
  default = 2
}

variable "cpu_target" {
  description = "Target average CPU utilization (%) for the target tracking policy"
  type        = number
  default     = 50
}

variable "requests_per_target" {
  description = "Target number of ALB requests per instance (per minute) for the second scaling policy"
  type        = number
  default     = 1000
}

variable "agent_user_name" {
  description = "Read-only IAM user for the AI agent (Claude Code MCP servers)"
  type        = string
  default     = "todoai-mcp-agent"
}

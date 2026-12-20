# ---------------------------------------------------------------------------
# Separate read-only IAM user for the AI agent (Claude Code + AWS MCP servers).
# The agent can inspect the infrastructure but cannot change or delete anything.
# Note: the secret key is stored in the local Terraform state - keep state private.
# ---------------------------------------------------------------------------

resource "aws_iam_user" "agent" {
  name = var.agent_user_name
}

data "aws_iam_policy_document" "agent_readonly" {
  statement {
    sid = "ReadOnlyProjectServices"
    actions = [
      "sts:GetCallerIdentity",
      "ec2:Describe*",
      "elasticloadbalancing:Describe*",
      "autoscaling:Describe*",
      "ecr:DescribeRepositories",
      "ecr:DescribeImages",
      "ecr:DescribeImageScanFindings",
      "ecr:ListImages",
      "ecr:GetLifecyclePolicy",
      "route53:Get*",
      "route53:List*",
      "codebuild:BatchGetBuilds",
      "codebuild:BatchGetProjects",
      "codebuild:ListBuilds",
      "codebuild:ListBuildsForProject",
      "codebuild:ListProjects",
      "logs:DescribeLogGroups",
      "logs:DescribeLogStreams",
      "logs:GetLogEvents",
      "logs:FilterLogEvents",
      "cloudwatch:Describe*",
      "cloudwatch:Get*",
      "cloudwatch:List*",
      "iam:GetRole",
      "iam:GetUser",
      "iam:ListAttachedRolePolicies",
      "iam:ListRolePolicies",
      "iam:GetRolePolicy",
      "iam:GetInstanceProfile",
      "s3:ListAllMyBuckets",
      "s3:GetBucketLocation",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_user_policy" "agent_readonly" {
  name   = "${local.name}-agent-readonly"
  user   = aws_iam_user.agent.name
  policy = data.aws_iam_policy_document.agent_readonly.json
}

resource "aws_iam_access_key" "agent" {
  user = aws_iam_user.agent.name
}

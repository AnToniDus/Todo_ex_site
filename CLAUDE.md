# ToDoAI on AWS — notes for the AI agent

This repo contains a static React app (ToDoAI) and Terraform in `terraform/` that deploys it to AWS (eu-north-1):

- **ECR** repo `todoai`; the image is built by a one-off EC2 instance `todoai-image-builder` (launch template `todoai-builder-*`, source zip in S3 bucket `todoai-build-src-<account>`); the builder terminates itself after pushing.
- **ALB** `todoai-alb` → target group `todoai-tg` (health check `GET /health` → 200).
- **ASG** `todoai-asg` (Amazon Linux 2023, docker, image from ECR), min 2 / max 4, target tracking policies `todoai-cpu-target` (CPU 50%) and `todoai-requests-per-target`.
- **Route53** hosted zone `testitsteptest.pp.ua`, alias A records for the apex and `www` → ALB.
- IAM user `todoai-mcp-agent` with a read-only policy — the AWS MCP server runs as this user (profile `todoai-agent`).

## Rules

- The MCP server is **read-only** (`READ_OPERATIONS_ONLY=true` + read-only IAM policy). Never try to create, change or delete AWS resources; infrastructure changes are made only through Terraform by the user.
- Never print or store access keys or other secrets.

## Verification checklist

When asked to verify the infrastructure, check and report each item:

1. `sts get-caller-identity` → user `todoai-mcp-agent`.
2. ECR repo `todoai` has an image whose tag equals the Terraform output `image_tag`.
3. No `todoai-image-builder` instance is left running (all builders are `terminated`).
4. ASG `todoai-asg`: instances `InService` / `Healthy`, spread across 2 AZs; scaling policies exist.
5. Target group `todoai-tg`: all targets `healthy`.
6. ALB `todoai-alb` is `active`, listener on port 80 forwards to `todoai-tg`.
7. Route53 zone `testitsteptest.pp.ua`: A alias records (apex, www) point to the ALB; compare the zone NS with the NS returned by public DNS for the domain.
8. HTTP check: `http://<alb dns>/health` and `http://testitsteptest.pp.ua/` return 200.

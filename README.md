# ToDoAI на AWS: Docker → ECR → ALB + Auto Scaling → Route53

Статичний React-застосунок [ToDoAI](https://github.com/macnaer/ToDoAI), який повністю розгортається одним `terraform apply`.

## Що створює Terraform

| Крок завдання | Ресурси | Файл |
|---|---|---|
| 1. Docker image | multi-stage `app/Dockerfile` (node → nginx), збірка на одноразовій **EC2-збиральні** (локальний Docker не потрібен) | `app/Dockerfile`, `terraform/ecr_build.tf` |
| 2. Push в Amazon ECR | ECR repo `todoai`, тег = хеш коду, lifecycle (5 останніх образів) | `terraform/ecr_build.tf` |
| 3. Application Load Balancer | VPC (2 публічні підмережі в 2 AZ), ALB, target group (`/health`), listener :80 | `terraform/network.tf`, `terraform/alb.tf` |
| 3a. Autoscaling policy | Launch template (Amazon Linux 2023 + docker), ASG 2–4 інстанси, target tracking по CPU 50% і по запитах на інстанс, rolling instance refresh | `terraform/asg.tf` |
| 4. Доступ за іменем | Route53 hosted zone `testitsteptest.pp.ua`, alias A-записи (apex і `www`) на ALB | `terraform/dns.tf` |
| AI-агент | read-only IAM-юзер `todoai-mcp-agent`, `.mcp.json` з AWS MCP-серверами для Claude Code, `CLAUDE.md` з чек-листом перевірки | `terraform/agent_iam.tf` |

```
 Користувач ──► testitsteptest.pp.ua (Route53) ──► ALB :80 ──► Target group ──► ASG (2–4 × EC2, docker)
                                                                                  ▲
 terraform apply ──► S3 (zip коду) ──► EC2 builder (docker build) ──► ECR ──────────┘ (pull)
```

## Підготовка (один раз)

1. **Права для юзера, під яким запускається Terraform** (AWS CLI профіль `default`). IAM → Users → твій юзер → Add permissions → Attach policies directly:
   `AmazonEC2FullAccess`, `ElasticLoadBalancingFullAccess`, `AutoScalingFullAccess`, `AmazonS3FullAccess`,
   `AmazonEC2ContainerRegistryFullAccess`, `AmazonRoute53FullAccess`, `IAMFullAccess`.
2. Встановлені **Terraform** і **AWS CLI**, `aws sts get-caller-identity` показує твого юзера.
3. Для перевірки AI-агентом: **Claude Code** і **uv** (`powershell -ExecutionPolicy ByPass -c "irm https://astral.sh/uv/install.ps1 | iex"`).

## Запуск

```powershell
git clone https://github.com/AnToniDus/Todo_ex_site.git
cd Todo_ex_site\terraform
terraform init
terraform apply
```

Apply триває ~10 хв: Terraform запускає EC2 `todoai-image-builder`, яка збирає образ, пушить його в ECR і сама видаляється (Terraform чекає, поки тег з'явиться в ECR), потім піднімаються інстанси ASG.

> CodeBuild не використовується: на нових AWS-акаунтах квота CodeBuild часто дорівнює 0 (`AccountLimitExceededException`).

Після першого apply пропиши 4 NS-сервери з `terraform output name_servers` у налаштуваннях домену в реєстратора. Поки NS не оновились, сайт доступний за `terraform output alb_url`.

## Перевірка AI-агентом (Claude Code + MCP)

```powershell
# профіль для read-only юзера агента (секрет не виводиться на екран)
aws configure set aws_access_key_id (terraform output -raw agent_access_key_id) --profile todoai-agent
aws configure set aws_secret_access_key (terraform output -raw agent_secret_access_key) --profile todoai-agent
aws configure set region eu-north-1 --profile todoai-agent

cd ..
claude
```

У Claude Code: `/mcp` → мають бути `aws-api` і `aws-docs`. Далі попроси: *«Перевір інфраструктуру за чек-листом з CLAUDE.md»*.

## Оновлення застосунку

Зміни код у `src/` → `terraform apply`. Новий хеш коду → новий білд → нова версія launch template → ASG по черзі замінює інстанси.

## Видалення

```powershell
terraform destroy
```

Після повторного створення hosted zone NS-сервери будуть нові, їх треба знову прописати в реєстратора.

## Локальна розробка застосунку

```bash
cd app
npm install
npm run dev
```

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

## Як це працює

```mermaid
flowchart TB
  subgraph G1["1 · terraform apply: збірка Docker-образу → ECR"]
    direction LR
    TF["terraform apply<br/>твій ПК (PowerShell)"] -->|zip коду| SRC["S3<br/>код app/ у zip"]
    SRC -->|завантажує код| BLD["EC2 todoai-image-builder<br/>docker build"]
    BLD -->|docker push| ECR["ECR todoai<br/>тег = хеш коду"]
  end
  subgraph G2["2 · Запит користувача: домен → ALB → Auto Scaling"]
    direction LR
    USR["Браузер<br/>користувача"] -->|DNS-запит| R53["Route53<br/>testitsteptest.pp.ua<br/>alias A → ALB"]
    R53 -->|alias A| ALB["ALB todoai-alb<br/>HTTP :80"]
    ALB -->|HTTP :80| TG["Target group todoai-tg<br/>health check /health"]
    TG -->|лише healthy| ASG["ASG todoai-asg<br/>2–4 × EC2 t3.micro<br/>docker: nginx"]
    POL["Autoscaling policy<br/>CPU 50% + запити на інстанс"] -->|додає / прибирає EC2| ASG
  end
  subgraph G3["3 · Перевірка AI-агентом (Claude Code + MCP)"]
    direction LR
    CC["Claude Code<br/>чек-лист CLAUDE.md"] -->|викликає| MCP["MCP-сервер aws-api<br/>профіль todoai-agent<br/>лише читання"]
    MCP -->|Describe / List| API["AWS API<br/>IAM todoai-mcp-agent<br/>(read-only)"]
    API -->|стан ресурсів| REP["Звіт агента<br/>8/8 пунктів ✅"]
  end
  G1 -->|"ASG тягне образ з ECR (docker pull)"| G2
  G2 ~~~ G3

  classDef local fill:#eceff1,stroke:#607d8b,color:#1b1b1b
  classDef aws fill:#dbeafe,stroke:#2563eb,color:#1b1b1b
  class TF,USR,CC,MCP,REP local
  class SRC,BLD,ECR,R53,ALB,TG,ASG,POL,API aws
```

Сірі блоки — те, що працює поза AWS (твій ПК, браузер, Claude Code), сині — ресурси AWS, які створює Terraform.

1. **`terraform apply`** пакує `app/` у zip, кладе в S3 і запускає одноразову EC2. Вона збирає Docker-образ, пушить його в ECR і сама видаляється.
2. **Запит користувача**: Route53 віддає для `testitsteptest.pp.ua` адресу ALB, ALB шле запит лише на healthy інстанси ASG, а autoscaling policy тримає від 2 до 4 інстансів залежно від CPU і кількості запитів.
3. **Перевірка**: Claude Code через MCP-сервер `aws-api` читає стан ресурсів від імені read-only юзера `todoai-mcp-agent` і звітує за чек-листом з `CLAUDE.md`.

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

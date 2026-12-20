# ---------------------------------------------------------------------------
# 1-2. Docker image: built on a one-off EC2 "builder" instance and pushed to ECR.
#      No local Docker needed: Terraform zips app/, uploads it to S3 and starts
#      the builder from a launch template. The builder downloads the zip,
#      runs `docker build`, pushes to ECR and terminates itself.
#      The build script waits until the image tag appears in ECR.
#      (CodeBuild is not used: new AWS accounts often have a CodeBuild quota of 0.)
# ---------------------------------------------------------------------------

resource "aws_ecr_repository" "app" {
  name                 = local.name
  image_tag_mutability = "MUTABLE"
  force_delete         = true # lets `terraform destroy` remove the repo with images

  image_scanning_configuration {
    scan_on_push = true
  }
}

resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep only the last 5 images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 5
      }
      action = { type = "expire" }
    }]
  })
}

# --- Build source in S3 -----------------------------------------------------

resource "aws_s3_bucket" "build_src" {
  bucket        = "${local.name}-build-src-${local.account_id}"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "build_src" {
  bucket                  = aws_s3_bucket.build_src.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

data "archive_file" "app" {
  type        = "zip"
  source_dir  = local.app_dir
  output_path = "${path.module}/.build/app.zip"
  excludes    = ["node_modules", "dist"]
}

resource "aws_s3_object" "app_src" {
  bucket = aws_s3_bucket.build_src.id
  key    = "source/app-${local.image_tag}.zip"
  source = data.archive_file.app.output_path

  # Upload only when the application code changes (the key contains the code hash)
  lifecycle {
    ignore_changes = [source, etag]
  }
}

# --- Builder instance role: read source from S3, push to ECR ---------------

resource "aws_iam_role" "builder" {
  name               = "${local.name}-builder-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
}

data "aws_iam_policy_document" "builder" {
  statement {
    sid       = "ReadSource"
    actions   = ["s3:GetObject", "s3:ListBucket"]
    resources = [aws_s3_bucket.build_src.arn, "${aws_s3_bucket.build_src.arn}/*"]
  }

  statement {
    sid       = "EcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "EcrPush"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:PutImage",
      "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer",
    ]
    resources = [aws_ecr_repository.app.arn]
  }
}

resource "aws_iam_role_policy" "builder" {
  name   = "${local.name}-builder"
  role   = aws_iam_role.builder.id
  policy = data.aws_iam_policy_document.builder.json
}

resource "aws_iam_instance_profile" "builder" {
  name = "${local.name}-builder-profile"
  role = aws_iam_role.builder.name
}

resource "aws_security_group" "builder" {
  name        = "${local.name}-builder-sg"
  description = "Image builder: outbound only"
  vpc_id      = aws_vpc.this.id

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${local.name}-builder-sg" }
}

# --- Builder launch template ---------------------------------------------------

locals {
  builder_user_data = <<-EOT
    #!/bin/bash
    set -euxo pipefail
    # Always power off at the end (success or failure) -> instance is terminated
    trap 'sleep 30; shutdown -h now' EXIT

    # t3.micro has 1 GB RAM: add swap for npm ci / vite build
    fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile

    dnf install -y docker unzip
    systemctl start docker

    mkdir -p /build && cd /build
    aws s3 cp "s3://${aws_s3_bucket.build_src.id}/${aws_s3_object.app_src.key}" app.zip --region ${var.region}
    unzip -q app.zip

    REGISTRY="${split("/", aws_ecr_repository.app.repository_url)[0]}"
    REPO="${aws_ecr_repository.app.repository_url}"
    aws ecr get-login-password --region ${var.region} | docker login --username AWS --password-stdin "$REGISTRY"

    docker build -t "$REPO:${local.image_tag}" -t "$REPO:latest" .
    docker push "$REPO:${local.image_tag}"
    docker push "$REPO:latest"
    echo "BUILD_OK ${local.image_tag}"
  EOT
}

resource "aws_launch_template" "builder" {
  name_prefix                          = "${local.name}-builder-"
  image_id                             = data.aws_ami.al2023.id
  instance_type                        = var.instance_type
  instance_initiated_shutdown_behavior = "terminate"
  user_data                            = base64encode(local.builder_user_data)

  iam_instance_profile {
    arn = aws_iam_instance_profile.builder.arn
  }

  network_interfaces {
    subnet_id                   = aws_subnet.public[0].id
    associate_public_ip_address = true
    security_groups             = [aws_security_group.builder.id]
    delete_on_termination       = true
  }

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name     = "${local.name}-image-builder"
      ImageTag = local.image_tag
    }
  }

  depends_on = [aws_iam_role_policy.builder, aws_route_table_association.public]
}

# Starts the builder and waits until the image tag is in ECR. Re-runs only when the app code changes.
resource "terraform_data" "image_build" {
  triggers_replace = [local.image_tag]

  provisioner "local-exec" {
    interpreter = local.is_windows ? ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File"] : ["/bin/bash"]
    command     = local.is_windows ? "${path.module}/scripts/build.ps1" : "${path.module}/scripts/build.sh"

    environment = {
      AWS_PROFILE        = var.aws_profile
      AWS_REGION         = var.region
      REPO_NAME          = aws_ecr_repository.app.name
      IMAGE_TAG          = local.image_tag
      BUILDER_LT_ID      = aws_launch_template.builder.id
      BUILDER_LT_VERSION = tostring(aws_launch_template.builder.latest_version)
    }
  }
}

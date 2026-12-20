# ---------------------------------------------------------------------------
# 1-2. Docker image: built by AWS CodeBuild from this repo and pushed to ECR.
#      No local Docker needed: Terraform zips the app, uploads it to S3,
#      starts the build and waits until the image is in ECR.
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
  excludes = [
    ".git", ".git/**",
    "terraform", "terraform/**",
    "node_modules", "node_modules/**",
    "dist", "dist/**",
    ".claude", ".claude/**",
  ]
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

# --- CodeBuild --------------------------------------------------------------

data "aws_iam_policy_document" "codebuild_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["codebuild.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "codebuild" {
  name               = "${local.name}-codebuild-role"
  assume_role_policy = data.aws_iam_policy_document.codebuild_assume.json
}

data "aws_iam_policy_document" "codebuild" {
  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["*"]
  }

  statement {
    sid       = "ReadSource"
    actions   = ["s3:GetObject", "s3:GetObjectVersion", "s3:GetBucketLocation", "s3:ListBucket"]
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

resource "aws_iam_role_policy" "codebuild" {
  name   = "${local.name}-codebuild"
  role   = aws_iam_role.codebuild.id
  policy = data.aws_iam_policy_document.codebuild.json
}

resource "aws_codebuild_project" "image" {
  name          = "${local.name}-image-build"
  description   = "Builds the ToDoAI Docker image and pushes it to ECR"
  service_role  = aws_iam_role.codebuild.arn
  build_timeout = 20

  artifacts {
    type = "NO_ARTIFACTS"
  }

  environment {
    compute_type    = "BUILD_GENERAL1_SMALL"
    image           = "aws/codebuild/amazonlinux-x86_64-standard:5.0"
    type            = "LINUX_CONTAINER"
    privileged_mode = true # required for docker build

    environment_variable {
      name  = "REPO_URL"
      value = aws_ecr_repository.app.repository_url
    }
    environment_variable {
      name  = "ECR_REGISTRY"
      value = split("/", aws_ecr_repository.app.repository_url)[0]
    }
    environment_variable {
      name  = "IMAGE_TAG"
      value = local.image_tag
    }
  }

  source {
    type      = "S3"
    location  = "${aws_s3_bucket.build_src.id}/${aws_s3_object.app_src.key}"
    buildspec = <<-YAML
      version: 0.2
      phases:
        pre_build:
          commands:
            - echo "Logging in to $ECR_REGISTRY"
            - aws ecr get-login-password --region $AWS_DEFAULT_REGION | docker login --username AWS --password-stdin $ECR_REGISTRY
        build:
          commands:
            - echo "Building $REPO_URL:$IMAGE_TAG"
            - docker build -t $REPO_URL:$IMAGE_TAG -t $REPO_URL:latest .
            - docker push $REPO_URL:$IMAGE_TAG
            - docker push $REPO_URL:latest
    YAML
  }

  logs_config {
    cloudwatch_logs {
      group_name = "/codebuild/${local.name}-image-build"
    }
  }

  depends_on = [aws_iam_role_policy.codebuild]
}

# Starts the build and waits for SUCCEEDED. Re-runs only when the app code changes.
resource "terraform_data" "image_build" {
  triggers_replace = [local.image_tag, aws_codebuild_project.image.arn]

  provisioner "local-exec" {
    interpreter = local.is_windows ? ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File"] : ["/bin/bash"]
    command     = local.is_windows ? "${path.module}/scripts/build.ps1" : "${path.module}/scripts/build.sh"

    environment = {
      AWS_PROFILE     = var.aws_profile
      AWS_REGION      = var.region
      PROJECT         = aws_codebuild_project.image.name
      SOURCE_LOCATION = "${aws_s3_bucket.build_src.id}/${aws_s3_object.app_src.key}"
      IMAGE_TAG       = local.image_tag
    }
  }
}

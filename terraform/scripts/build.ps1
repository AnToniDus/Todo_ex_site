# Starts the one-off EC2 image builder and waits until the image tag appears in ECR.
# Called by Terraform (terraform_data.image_build) on Windows. Inputs come from environment variables.
# Native-command errors are checked through $LASTEXITCODE, so keep 'Continue' here.
$ErrorActionPreference = 'Continue'

function Test-Image {
  & aws ecr describe-images --repository-name $env:REPO_NAME --image-ids "imageTag=$($env:IMAGE_TAG)" `
    --region $env:AWS_REGION --query 'imageDetails[0].imageDigest' --output text 2>$null | Out-Null
  return ($LASTEXITCODE -eq 0)
}

if (Test-Image) {
  Write-Host "Image $($env:REPO_NAME):$($env:IMAGE_TAG) already exists in ECR, skipping build"
  exit 0
}

$instanceId = & aws ec2 run-instances `
  --launch-template "LaunchTemplateId=$($env:BUILDER_LT_ID),Version=$($env:BUILDER_LT_VERSION)" `
  --region $env:AWS_REGION --query 'Instances[0].InstanceId' --output text
if ($LASTEXITCODE -ne 0 -or -not $instanceId) { throw "Failed to start the image builder instance" }
$instanceId = $instanceId.Trim()
Write-Host "Image builder started: $instanceId (tag $($env:IMAGE_TAG)). Building takes ~5 min."

$deadline = (Get-Date).AddMinutes(25)
while ((Get-Date) -lt $deadline) {
  Start-Sleep -Seconds 20
  if (Test-Image) {
    Write-Host "Image pushed to ECR: $($env:REPO_NAME):$($env:IMAGE_TAG)"
    exit 0
  }
  $state = & aws ec2 describe-instances --instance-ids $instanceId --region $env:AWS_REGION `
    --query 'Reservations[0].Instances[0].State.Name' --output text 2>$null
  if ($state) { $state = $state.Trim() }
  Write-Host "  builder $instanceId : $state, waiting for image..."
  if ($state -eq 'terminated' -or $state -eq 'shutting-down') {
    Start-Sleep -Seconds 15
    if (Test-Image) { Write-Host "Image pushed to ECR"; exit 0 }
    throw "Builder $instanceId stopped without pushing the image. Log: aws ec2 get-console-output --instance-id $instanceId --latest --output text"
  }
}

& aws ec2 terminate-instances --instance-ids $instanceId --region $env:AWS_REGION | Out-Null
throw "Timed out waiting for the image. Log: aws ec2 get-console-output --instance-id $instanceId --latest --output text"

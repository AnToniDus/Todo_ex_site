# Starts the CodeBuild project and waits until the image is pushed to ECR.
# Called by Terraform (terraform_data.image_build) on Windows. Inputs come from environment variables.
$ErrorActionPreference = 'Stop'

$startArgs = @(
  'codebuild', 'start-build',
  '--project-name', $env:PROJECT,
  '--region', $env:AWS_REGION,
  '--source-location-override', $env:SOURCE_LOCATION,
  '--environment-variables-override', "name=IMAGE_TAG,value=$($env:IMAGE_TAG),type=PLAINTEXT",
  '--query', 'build.id',
  '--output', 'text'
)
$buildId = & aws @startArgs
if ($LASTEXITCODE -ne 0 -or -not $buildId) { throw "Failed to start CodeBuild project $($env:PROJECT)" }
$buildId = $buildId.Trim()
Write-Host "CodeBuild started: $buildId (image tag $($env:IMAGE_TAG))"

$deadline = (Get-Date).AddMinutes(25)
do {
  Start-Sleep -Seconds 15
  $status = & aws codebuild batch-get-builds --ids $buildId --region $env:AWS_REGION --query 'builds[0].buildStatus' --output text
  if ($LASTEXITCODE -ne 0) { throw "Failed to read build status for $buildId" }
  $status = $status.Trim()
  Write-Host "  build status: $status"
} while ($status -eq 'IN_PROGRESS' -and (Get-Date) -lt $deadline)

if ($status -ne 'SUCCEEDED') {
  throw "CodeBuild finished with status '$status'. Check logs: AWS Console -> CodeBuild -> $($env:PROJECT) -> build history"
}
Write-Host "Image pushed to ECR with tag $($env:IMAGE_TAG)"

#!/usr/bin/env bash
# Starts the CodeBuild project and waits until the image is pushed to ECR.
# Called by Terraform (terraform_data.image_build) on Linux/macOS. Inputs come from environment variables.
set -euo pipefail

build_id=$(aws codebuild start-build \
  --project-name "$PROJECT" \
  --region "$AWS_REGION" \
  --source-location-override "$SOURCE_LOCATION" \
  --environment-variables-override "name=IMAGE_TAG,value=${IMAGE_TAG},type=PLAINTEXT" \
  --query 'build.id' --output text)
echo "CodeBuild started: $build_id (image tag $IMAGE_TAG)"

deadline=$(( $(date +%s) + 25 * 60 ))
status="IN_PROGRESS"
while [ "$status" = "IN_PROGRESS" ] && [ "$(date +%s)" -lt "$deadline" ]; do
  sleep 15
  status=$(aws codebuild batch-get-builds --ids "$build_id" --region "$AWS_REGION" \
    --query 'builds[0].buildStatus' --output text)
  echo "  build status: $status"
done

if [ "$status" != "SUCCEEDED" ]; then
  echo "CodeBuild finished with status '$status'. Check logs: AWS Console -> CodeBuild -> $PROJECT" >&2
  exit 1
fi
echo "Image pushed to ECR with tag $IMAGE_TAG"

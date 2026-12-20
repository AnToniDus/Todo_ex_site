#!/usr/bin/env bash
# Starts the one-off EC2 image builder and waits until the image tag appears in ECR.
# Called by Terraform (terraform_data.image_build) on Linux/macOS. Inputs come from environment variables.
set -uo pipefail

image_exists() {
  aws ecr describe-images --repository-name "$REPO_NAME" --image-ids "imageTag=$IMAGE_TAG" \
    --region "$AWS_REGION" >/dev/null 2>&1
}

if image_exists; then
  echo "Image $REPO_NAME:$IMAGE_TAG already exists in ECR, skipping build"
  exit 0
fi

instance_id=$(aws ec2 run-instances \
  --launch-template "LaunchTemplateId=$BUILDER_LT_ID,Version=$BUILDER_LT_VERSION" \
  --region "$AWS_REGION" --query 'Instances[0].InstanceId' --output text) || {
  echo "Failed to start the image builder instance" >&2; exit 1; }
echo "Image builder started: $instance_id (tag $IMAGE_TAG). Building takes ~5 min."

deadline=$(( $(date +%s) + 25 * 60 ))
while [ "$(date +%s)" -lt "$deadline" ]; do
  sleep 20
  if image_exists; then
    echo "Image pushed to ECR: $REPO_NAME:$IMAGE_TAG"
    exit 0
  fi
  state=$(aws ec2 describe-instances --instance-ids "$instance_id" --region "$AWS_REGION" \
    --query 'Reservations[0].Instances[0].State.Name' --output text 2>/dev/null)
  echo "  builder $instance_id : $state, waiting for image..."
  if [ "$state" = "terminated" ] || [ "$state" = "shutting-down" ]; then
    sleep 15
    if image_exists; then echo "Image pushed to ECR"; exit 0; fi
    echo "Builder $instance_id stopped without pushing the image. Log: aws ec2 get-console-output --instance-id $instance_id --latest --output text" >&2
    exit 1
  fi
done

aws ec2 terminate-instances --instance-ids "$instance_id" --region "$AWS_REGION" >/dev/null
echo "Timed out waiting for the image. Log: aws ec2 get-console-output --instance-id $instance_id --latest --output text" >&2
exit 1

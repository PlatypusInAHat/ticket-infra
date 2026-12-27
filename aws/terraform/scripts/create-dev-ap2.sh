#!/usr/bin/env bash
set -Eeuo pipefail

ENVIRONMENT="${ENVIRONMENT:-dev}"
AWS_REGION="${AWS_REGION:-ap-southeast-2}"
TF_STATE_REGION="${TF_STATE_REGION:-$AWS_REGION}"
TF_STATE_BUCKET="${TF_STATE_BUCKET:-}"
TF_LOCK_TABLE="${TF_LOCK_TABLE:-}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TERRAFORM_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
VAR_FILE="$TERRAFORM_ROOT/environments/$ENVIRONMENT/terraform.tfvars"
LAYERS=("00-networking" "01-kubernetes" "02-data" "03-storage" "04-observability")

die() {
  echo "ERROR: $*" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || die "Missing command: $1"
}

require_env() {
  [[ -n "${!1:-}" ]] || die "Missing environment variable: $1"
}

require_command terraform
require_command aws
require_command curl

[[ "$ENVIRONMENT" == "dev" ]] || die "This script currently supports only ENVIRONMENT=dev"
[[ -f "$VAR_FILE" ]] || die "Missing tfvars file: $VAR_FILE"

export AWS_REGION AWS_DEFAULT_REGION="$AWS_REGION"

echo "Checking AWS identity..."
aws sts get-caller-identity --region "$AWS_REGION" >/dev/null
AWS_ACCOUNT_ID="$(aws sts get-caller-identity --region "$AWS_REGION" --query Account --output text)"
TF_STATE_BUCKET="${TF_STATE_BUCKET:-ticketstage-tfstate-${AWS_ACCOUNT_ID}-ap2}"
TF_LOCK_TABLE="${TF_LOCK_TABLE:-ticketstage-terraform-locks-ap2}"

ensure_state_backend() {
  if ! aws s3api head-bucket --bucket "$TF_STATE_BUCKET" --region "$AWS_REGION" >/dev/null 2>&1; then
    aws s3api create-bucket \
      --bucket "$TF_STATE_BUCKET" \
      --region "$AWS_REGION" \
      --create-bucket-configuration LocationConstraint="$AWS_REGION" >/dev/null
  fi

  aws s3api put-bucket-versioning \
    --bucket "$TF_STATE_BUCKET" \
    --region "$AWS_REGION" \
    --versioning-configuration Status=Enabled >/dev/null
  aws s3api put-bucket-encryption \
    --bucket "$TF_STATE_BUCKET" \
    --region "$AWS_REGION" \
    --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}' >/dev/null
  aws s3api put-public-access-block \
    --bucket "$TF_STATE_BUCKET" \
    --region "$AWS_REGION" \
    --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true >/dev/null

  if ! aws dynamodb describe-table --table-name "$TF_LOCK_TABLE" --region "$AWS_REGION" >/dev/null 2>&1; then
    aws dynamodb create-table \
      --table-name "$TF_LOCK_TABLE" \
      --region "$AWS_REGION" \
      --attribute-definitions AttributeName=LockID,AttributeType=S \
      --key-schema AttributeName=LockID,KeyType=HASH \
      --billing-mode PAY_PER_REQUEST >/dev/null
  fi
  aws dynamodb wait table-exists --table-name "$TF_LOCK_TABLE" --region "$AWS_REGION"
}

ensure_state_backend

PUBLIC_IP="$(curl -fsS https://checkip.amazonaws.com | tr -d '[:space:]')"
[[ "$PUBLIC_IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "Unable to determine public IP"

init_layer() {
  local layer="$1"
  local layer_dir="$TERRAFORM_ROOT/layers/$layer"

  echo ":: $layer - terraform init"
  terraform -chdir="$layer_dir" init -reconfigure \
    -backend-config="bucket=$TF_STATE_BUCKET" \
    -backend-config="key=$ENVIRONMENT/$layer/terraform.tfstate" \
    -backend-config="region=$TF_STATE_REGION" \
    -backend-config="dynamodb_table=$TF_LOCK_TABLE" \
    -backend-config="encrypt=true"

  terraform -chdir="$layer_dir" validate
}

apply_layer() {
  local layer="$1"
  local layer_dir="$TERRAFORM_ROOT/layers/$layer"
  local plan_file="${TMPDIR:-/tmp}/ticketstage-$ENVIRONMENT-$layer.plan"
  local -a extra_vars=()

  if [[ "$layer" != "00-networking" ]]; then
    extra_vars+=(
      -var="terraform_state_bucket=$TF_STATE_BUCKET"
      -var="terraform_state_region=$TF_STATE_REGION"
    )
  fi

  if [[ "$layer" == "01-kubernetes" ]]; then
    extra_vars+=(
      -var="endpoint_public_access=true"
      -var="cluster_endpoint_public_access_cidrs=[\"$PUBLIC_IP/32\"]"
    )
  fi

  echo ":: $layer - terraform plan"
  terraform -chdir="$layer_dir" plan \
    -var-file="$VAR_FILE" \
    -var="aws_region=$AWS_REGION" \
    "${extra_vars[@]}" \
    -out="$plan_file"

  echo ":: $layer - terraform apply"
  terraform -chdir="$layer_dir" apply -auto-approve "$plan_file"
  rm -f "$plan_file"
}

for layer in "${LAYERS[@]}"; do
  init_layer "$layer"
done

for layer in "${LAYERS[@]}"; do
  if [[ "$layer" == "02-data" ]]; then
    for var in \
      TF_VAR_mongodb_public_key \
      TF_VAR_mongodb_private_key \
      TF_VAR_mongodb_org_id \
      TF_VAR_mongodb_username \
      TF_VAR_mongodb_password \
      TF_VAR_mq_admin_username \
      TF_VAR_mq_admin_password; do
      require_env "$var"
    done
  fi

  if [[ "$layer" == "03-storage" ]]; then
    for var in \
      TF_VAR_mongodb_connection_string \
      TF_VAR_mongodb_username \
      TF_VAR_jwt_secret \
      TF_VAR_rabbitmq_username \
      TF_VAR_rabbitmq_password \
      TF_VAR_rabbitmq_url \
      TF_VAR_eks_service_account_role_arn; do
      require_env "$var"
    done
  fi

  apply_layer "$layer"
done

echo "Create complete."

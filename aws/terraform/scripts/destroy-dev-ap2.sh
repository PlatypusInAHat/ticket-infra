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
LAYERS=("04-observability" "03-storage" "02-data" "01-kubernetes" "00-networking")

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

ensure_eks_public_endpoint() {
  local cluster_name="$ENVIRONMENT-eks"
  local public_ip
  local current_cidrs

  public_ip="$(curl -fsS https://checkip.amazonaws.com | tr -d '[:space:]')"
  [[ "$public_ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "Unable to determine public IP"
  current_cidrs="$(aws eks describe-cluster \
    --name "$cluster_name" \
    --region "$AWS_REGION" \
    --query 'cluster.resourcesVpcConfig.publicAccessCidrs' \
    --output text 2>/dev/null || true)"

  if [[ "$current_cidrs" != "$public_ip/32" ]]; then
    echo ":: Temporarily allowing $public_ip/32 to access EKS API"
    aws eks update-cluster-config \
      --name "$cluster_name" \
      --region "$AWS_REGION" \
      --resources-vpc-config "endpointPublicAccess=true,publicAccessCidrs=$public_ip/32" >/dev/null
    aws eks wait cluster-active --name "$cluster_name" --region "$AWS_REGION"
  fi
}

cleanup_orphaned_network_dependencies() {
  local vpc_ids
  local vpc_id
  local eni_ids
  local sg_ids
  local eni_id
  local sg_id
  local attempt

  vpc_ids="$(aws ec2 describe-vpcs \
    --region "$AWS_REGION" \
    --filters \
      "Name=tag:Environment,Values=$ENVIRONMENT" \
      "Name=tag:Project,Values=TicketBooking" \
    --query 'Vpcs[].VpcId' \
    --output text)"

  [[ -n "$vpc_ids" && "$vpc_ids" != "None" ]] || {
    echo ":: No dev VPC found; orphan cleanup skipped"
    return
  }

  [[ "$(wc -w <<<"$vpc_ids")" -eq 1 ]] || die "Expected one dev VPC, found: $vpc_ids"
  vpc_id="$vpc_ids"

  eni_ids="$(aws ec2 describe-network-interfaces \
    --region "$AWS_REGION" \
    --filters "Name=vpc-id,Values=$vpc_id" \
    --query "NetworkInterfaces[?starts_with(Description, 'aws-K8S-') && Status == 'available'].NetworkInterfaceId" \
    --output text)"

  if [[ -n "$eni_ids" && "$eni_ids" != "None" ]]; then
    for eni_id in $eni_ids; do
      echo ":: Deleting orphaned EKS network interface $eni_id"
      aws ec2 delete-network-interface --region "$AWS_REGION" --network-interface-id "$eni_id"
    done
  fi

  sg_ids="$(aws ec2 describe-security-groups \
    --region "$AWS_REGION" \
    --filters "Name=vpc-id,Values=$vpc_id" \
    --query "SecurityGroups[?starts_with(GroupName, 'eks-cluster-sg-${ENVIRONMENT}-eks-')].GroupId" \
    --output text)"

  if [[ -n "$sg_ids" && "$sg_ids" != "None" ]]; then
    for sg_id in $sg_ids; do
      echo ":: Deleting orphaned EKS security group $sg_id"
      for attempt in {1..12}; do
        if aws ec2 delete-security-group --region "$AWS_REGION" --group-id "$sg_id" >/dev/null 2>&1; then
          break
        fi
        [[ "$attempt" -lt 12 ]] || die "Unable to delete orphaned security group $sg_id"
        sleep 5
      done
    done
  fi
}

init_layer() {
  local layer="$1"
  local layer_dir="$TERRAFORM_ROOT/layers/$layer"

  terraform -chdir="$layer_dir" init -reconfigure \
    -backend-config="bucket=$TF_STATE_BUCKET" \
    -backend-config="key=$ENVIRONMENT/$layer/terraform.tfstate" \
    -backend-config="region=$TF_STATE_REGION" \
    -backend-config="dynamodb_table=$TF_LOCK_TABLE" \
    -backend-config="encrypt=true"
}

state_has_resources() {
  local layer="$1"
  local layer_dir="$TERRAFORM_ROOT/layers/$layer"
  local state_list

  state_list="$(terraform -chdir="$layer_dir" state list 2>/dev/null || true)"
  [[ -n "$state_list" ]]
}

require_destroy_vars() {
  local layer="$1"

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
}

destroy_layer() {
  local layer="$1"
  local layer_dir="$TERRAFORM_ROOT/layers/$layer"
  local -a extra_vars=()

  init_layer "$layer"
  state_has_resources "$layer" || {
    echo ":: $layer - no resources in state; skipping"
    return
  }

  require_destroy_vars "$layer"

  if [[ "$layer" == "01-kubernetes" ]]; then
    ensure_eks_public_endpoint
  fi

  if [[ "$layer" == "00-networking" ]]; then
    cleanup_orphaned_network_dependencies
  fi

  if [[ "$layer" != "00-networking" ]]; then
    extra_vars+=(
      -var="terraform_state_bucket=$TF_STATE_BUCKET"
      -var="terraform_state_region=$TF_STATE_REGION"
    )
  fi

  echo ":: $layer - terraform destroy"
  terraform -chdir="$layer_dir" destroy \
    -auto-approve \
    -var-file="$VAR_FILE" \
    -var="aws_region=$AWS_REGION" \
    "${extra_vars[@]}"
}

echo "Destroy order: ${LAYERS[*]}"
for layer in "${LAYERS[@]}"; do
  destroy_layer "$layer"
done

echo "Destroy complete. Terraform state bucket and lock table were intentionally retained."

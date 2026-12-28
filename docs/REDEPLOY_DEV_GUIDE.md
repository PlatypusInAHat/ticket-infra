# Hướng dẫn Deploy lại Hạ tầng & Ứng dụng TicketStage — Nhánh `dev` (`ap-southeast-2`)

Tài liệu này hướng dẫn từng bước dựng lại toàn bộ môi trường `dev` của TicketStage (AWS EKS + Redis + Amazon MQ + MongoDB Atlas + S3/CloudFront + Observability + 7 Microservices + Frontend) từ nhánh `dev` sau khi đã `destroy` để tiết kiệm chi phí/credit.

> **Lưu ý bảo mật:** Tuyệt đối **không** commit mật khẩu, MongoDB Atlas API Key, JWT secret, hoặc connection string vào Git. Mọi biến bí mật đều nạp qua biến môi trường (`TF_VAR_*`) hoặc AWS Secrets Manager khi triển khai.

---

## 1. Điều kiện tiên quyết & Thông số cố định

### Công cụ cần cài đặt
- **AWS CLI v2** (`aws --version`), hỗ trợ `aws login`
- **Terraform** `>= 1.5` (`terraform version`)
- **kubectl** (`kubectl version --client`)
- **Docker Desktop** có `docker buildx` hỗ trợ build `linux/arm64`
- **Node.js** `>= 20` & `npm`
- **MongoDB Atlas CLI** (`atlas --version`) — dùng để tạo API key/quản lý project Atlas

### Thông số môi trường `dev`
- **AWS Account ID:** `916718108125` (profile `location-app`)
- **AWS Region:** `ap-southeast-2` (Sydney)
- **Terraform Remote State (được giữ lại sau destroy, chi phí ~$0/tháng):**
  - S3 Bucket: `ticketstage-tfstate-916718108125-ap2`
  - DynamoDB Lock Table: `ticketstage-terraform-locks-ap2`
- **Hai repo tương ứng (cùng checkout nhánh `dev`):**
  - App: `PlatypusInAHat/ticket-booking` → `C:\DA\app`
  - Infra: `PlatypusInAHat/ticket-infra` → `C:\DA\infra`

### Ràng buộc đặc thù của tài khoản Free Tier (`916718108125`)
1. Chỉ được phép tạo EC2 thuộc nhóm **Free Tier eligible** → giữ nguyên `t4g.small` (ARM64, 2 vCPU / 2 GB RAM) trong `aws/terraform/environments/dev/terraform.tfvars`. Không đổi sang `t4g.medium` khi vẫn ở gói Free Tier.
2. SCP chặn `kms:TagResource` tại `us-east-1` → giữ `enable_waf_logging = false` trong `terraform.tfvars`.
3. Toàn bộ backend image phải build theo kiến trúc **`linux/arm64`** khớp với node Graviton `t4g.small`.

---

## 2. Bước 1 — Đăng nhập AWS & Cấu hình `credential_process` cho Terraform

Terraform AWS Provider v5.100 không đọc trực tiếp phiên `aws login`, và token tạm hết hạn sau 15 phút. Hãy tạo file config tạm (ngoài repo Git, ví dụ `C:\tmp\aws-tf-config`) để Terraform tự làm mới token:

```powershell
# 1. Đăng nhập AWS (mở trình duyệt xác thực)
aws login --profile location-app --region ap-southeast-2

# Kiểm tra đúng tài khoản 916718108125
aws sts get-caller-identity --profile location-app --region ap-southeast-2

# 2. Tạo AWS config dùng credential_process (tự refresh token mỗi 15 phút)
$tfAwsConfig = "$env:TEMP\ticketstage-aws-tf-config"
@"
[profile location-app-auto]
region = ap-southeast-2
credential_process = aws configure export-credentials --profile location-app --format process
"@ | Set-Content -Path $tfAwsConfig -Encoding Ascii

# 3. Đặt biến môi trường trong phiên PowerShell chạy Terraform
$env:AWS_CONFIG_FILE = $tfAwsConfig
$env:AWS_PROFILE = "location-app-auto"
$env:AWS_REGION = "ap-southeast-2"
$env:AWS_DEFAULT_REGION = "ap-southeast-2"
```

---

## 3. Bước 2 — Triển khai 5 tầng Terraform (`00` → `04`)

Đặt biến dùng chung trong phiên PowerShell:

```powershell
$INFRA_TF = "C:\DA\infra\aws\terraform"
$VAR_FILE = "$INFRA_TF\environments\dev\terraform.tfvars"
$STATE_BUCKET = "ticketstage-tfstate-916718108125-ap2"
$LOCK_TABLE = "ticketstage-terraform-locks-ap2"
$REGION = "ap-southeast-2"
$MY_IP = (Invoke-RestMethod "https://checkip.amazonaws.com").Trim()
Write-Host "Public IP: $MY_IP"
```

### 3.1 Tầng `00-networking` (VPC, Subnets, NAT Gateways, Security Groups)
```powershell
$L = "$INFRA_TF\layers\00-networking"
terraform -chdir=$L init -reconfigure `
  -backend-config="bucket=$STATE_BUCKET" `
  -backend-config="key=dev/00-networking/terraform.tfstate" `
  -backend-config="region=$REGION" `
  -backend-config="dynamodb_table=$LOCK_TABLE" `
  -backend-config="encrypt=true"

terraform -chdir=$L apply -auto-approve -var-file=$VAR_FILE -var="aws_region=$REGION"
```

### 3.2 Tầng `01-kubernetes` (EKS `dev-eks`, 3 Node Groups ARM64, ALB Controller, Cluster Autoscaler, Metrics Server, EBS CSI)
```powershell
$L = "$INFRA_TF\layers\01-kubernetes"
terraform -chdir=$L init -reconfigure `
  -backend-config="bucket=$STATE_BUCKET" `
  -backend-config="key=dev/01-kubernetes/terraform.tfstate" `
  -backend-config="region=$REGION" `
  -backend-config="dynamodb_table=$LOCK_TABLE" `
  -backend-config="encrypt=true"

$env:TF_VAR_endpoint_public_access = "true"
$env:TF_VAR_cluster_endpoint_public_access_cidrs = "[`"$MY_IP/32`"]"

terraform -chdir=$L apply -auto-approve `
  -var-file=$VAR_FILE `
  -var="aws_region=$REGION" `
  -var="terraform_state_bucket=$STATE_BUCKET" `
  -var="terraform_state_region=$REGION"

# Cập nhật kubeconfig và kiểm tra nodes
aws eks update-kubeconfig --name dev-eks --region $REGION --profile location-app
kubectl get nodes -o wide
```

> **Quan trọng — Tạo `StorageClass` `ticketstage-gp3` trước khi chạy tầng `04-observability`:**
> ```powershell
> kubectl apply -f C:\DA\infra\k8s\base\storageclass.yaml
> ```

### 3.3 Tầng `02-data` (MongoDB Self-hosted trên EC2 *hoặc* Atlas M0 + Amazon MQ RabbitMQ + ElastiCache Redis)

Tầng `02-data` hỗ trợ 2 chế độ qua biến `mongodb_mode` trong `terraform.tfvars`:
- **Phương án A — Tự dựng MongoDB 8.0 trên EC2 (`mongodb_mode = "ec2"`, mặc định mới — Khuyên dùng cho Load Test):**
  - Chạy trong Private Subnet, ổ EBS `gp3` 30 GiB (`3.000 IOPS`), `m7i-flex.large` (8 GB RAM, Free Tier eligible) hoặc `t4g.small` (2 GB RAM ARM64), tự khởi tạo **Single-Node Replica Set `rs0`** (hỗ trợ Transaction), bật `SCRAM-SHA-256` auth, mở sẵn port `27017` cho toàn bộ VPC (`10.0.0.0/16`) và quản trị không cần SSH qua **AWS SSM Session Manager**.
  - **Không cần tài khoản hay API key của MongoDB Atlas!** Chỉ cần nạp:
```powershell
$env:TF_VAR_mongodb_username   = "ticketstage_admin"
$env:TF_VAR_mongodb_password   = "<STRONG_MONGO_PASSWORD>"
$env:TF_VAR_mq_admin_username  = "ticketstage_mq"
$env:TF_VAR_mq_admin_password  = "<STRONG_MQ_PASSWORD>"
$env:TF_VAR_redis_auth_token   = "<STRONG_32CHAR_REDIS_TOKEN>"
```
  - *(Để kiểm tra quá trình bootstrap trên EC2: `aws ssm start-session --target <INSTANCE_ID> --region ap-southeast-2 --profile location-app` rồi chạy `sudo tail -f /var/log/mongodb-bootstrap.log` — mất ~90 giây để sẵn sàng.)*
  - *(Nếu muốn đổi sang máy nhỏ hơn: sửa `mongodb_ec2_instance_type = "t4g.small"` và `mongodb_ec2_wired_tiger_cache_gb = 0.75` trong `terraform.tfvars`.)*

- **Phương án B — MongoDB Atlas M0 (`mongodb_mode = "atlas"`):**
  - Đổi `mongodb_mode = "atlas"` trong `terraform.tfvars`, đăng nhập `atlas auth login`, tạo API key `ORG_OWNER` và nạp thêm 3 biến:
```powershell
$env:TF_VAR_mongodb_org_id      = "<ATLAS_ORG_ID>"
$env:TF_VAR_mongodb_public_key  = "<ATLAS_PUBLIC_KEY>"
$env:TF_VAR_mongodb_private_key = "<ATLAS_PRIVATE_KEY>"
```

Sau khi nạp biến theo Phương án A hoặc B, chạy `terraform apply`:
```powershell
$L = "$INFRA_TF\layers\02-data"
terraform -chdir=$L init -reconfigure `
  -backend-config="bucket=$STATE_BUCKET" `
  -backend-config="key=dev/02-data/terraform.tfstate" `
  -backend-config="region=$REGION" `
  -backend-config="dynamodb_table=$LOCK_TABLE" `
  -backend-config="encrypt=true"

terraform -chdir=$L apply -auto-approve `
  -var-file=$VAR_FILE `
  -var="aws_region=$REGION" `
  -var="terraform_state_bucket=$STATE_BUCKET" `
  -var="terraform_state_region=$REGION"
```

3. **Mở Security Group từ EKS Cluster SG sang Redis (`6379`) và Amazon MQ (`5671-5672`):**
   *(MongoDB EC2 đã mở sẵn `27017` cho Private VPC nên không cần mở tay; chỉ cần mở thêm cho Redis & Amazon MQ vì EKS Managed Node Groups gắn EKS Cluster SG mặc định `eks-cluster-sg-dev-eks-*`)*
```powershell
$EKS_CLUSTER_SG = aws eks describe-cluster --name dev-eks --region $REGION --profile location-app `
  --query "cluster.resourcesVpcConfig.clusterSecurityGroupId" --output text

$REDIS_SG = (terraform -chdir="$INFRA_TF\layers\02-data" output -raw redis_security_group_id)
$MQ_SG    = (terraform -chdir="$INFRA_TF\layers\02-data" output -raw mq_security_group_id)

aws ec2 authorize-security-group-ingress --region $REGION --profile location-app `
  --group-id $REDIS_SG --protocol tcp --port 6379 --source-group $EKS_CLUSTER_SG

aws ec2 authorize-security-group-ingress --region $REGION --profile location-app `
  --group-id $MQ_SG --protocol tcp --port 5671-5672 --source-group $EKS_CLUSTER_SG
```

### 3.4 Tầng `03-storage` (8 ECR Repos, S3 Frontend, CloudFront + WAFv2, AWS Secrets Manager)

Lấy outputs từ `02-data` và `01-kubernetes`, sau đó chạy `03-storage`:
```powershell
$MONGO_SRV = (terraform -chdir="$INFRA_TF\layers\02-data" output -raw mongodb_connection_string)
# Dạng đầy đủ có credentials: mongodb+srv://<user>:<pass>@<host>/ticket-booking?retryWrites=true&w=majority
$MQ_ENDPOINT = (terraform -chdir="$INFRA_TF\layers\02-data" output -raw mq_amqp_endpoint)
$REDIS_HOST  = (terraform -chdir="$INFRA_TF\layers\02-data" output -raw redis_primary_endpoint)
$APP_ROLE_ARN = (terraform -chdir="$INFRA_TF\layers\01-kubernetes" output -raw app_pod_role_arn)

$env:TF_VAR_mongodb_connection_string     = "<FULL_MONGODB_SRV_URI>"
$env:TF_VAR_mongodb_username              = $env:TF_VAR_mongodb_username
$env:TF_VAR_jwt_secret                    = "<STRONG_64HEX_JWT_SECRET>"
$env:TF_VAR_rabbitmq_username             = $env:TF_VAR_mq_admin_username
$env:TF_VAR_rabbitmq_password             = $env:TF_VAR_mq_admin_password
$env:TF_VAR_rabbitmq_url                  = "amqps://$($env:TF_VAR_mq_admin_username):$($env:TF_VAR_mq_admin_password)@$($MQ_ENDPOINT -replace '^amqps://','')"
$env:TF_VAR_redis_connection_url          = "rediss://:$($env:TF_VAR_redis_auth_token)@${REDIS_HOST}:6379"
$env:TF_VAR_eks_service_account_role_arn  = $APP_ROLE_ARN

$L = "$INFRA_TF\layers\03-storage"
terraform -chdir=$L init -reconfigure `
  -backend-config="bucket=$STATE_BUCKET" `
  -backend-config="key=dev/03-storage/terraform.tfstate" `
  -backend-config="region=$REGION" `
  -backend-config="dynamodb_table=$LOCK_TABLE" `
  -backend-config="encrypt=true"

terraform -chdir=$L apply -auto-approve `
  -var-file=$VAR_FILE `
  -var="aws_region=$REGION" `
  -var="terraform_state_bucket=$STATE_BUCKET" `
  -var="terraform_state_region=$REGION"
```

### 3.5 Tầng `04-observability` (CloudWatch + Prometheus/Grafana/Tempo/OTel Collector)
*(Tùy chọn — có thể bỏ qua nếu chỉ cần demo nhẹ, hoặc deploy đầy đủ để theo dõi Grafana/Tempo)*
```powershell
$L = "$INFRA_TF\layers\04-observability"
terraform -chdir=$L init -reconfigure `
  -backend-config="bucket=$STATE_BUCKET" `
  -backend-config="key=dev/04-observability/terraform.tfstate" `
  -backend-config="region=$REGION" `
  -backend-config="dynamodb_table=$LOCK_TABLE" `
  -backend-config="encrypt=true"

terraform -chdir=$L apply -auto-approve `
  -var-file=$VAR_FILE `
  -var="aws_region=$REGION" `
  -var="terraform_state_bucket=$STATE_BUCKET" `
  -var="terraform_state_region=$REGION"

kubectl -n monitoring get pods,pvc
```

---

## 4. Bước 3 — Build ARM64 Backend Images & Triển khai lên EKS

### 4.1 Build & Push `linux/arm64` lên 7 ECR Repos
*(Tất cả 7 microservices dùng chung 1 `C:\DA\app\backend\Dockerfile`)*

```powershell
$ACCOUNT_ID = "916718108125"
$ECR = "$ACCOUNT_ID.dkr.ecr.$REGION.amazonaws.com"
$TAG = "dev-$(Get-Date -Format 'yyyyMMdd')-opt"

aws ecr get-login-password --region $REGION --profile location-app |
  docker login --username AWS --password-stdin $ECR

docker buildx build --platform linux/arm64 `
  -f C:\DA\app\backend\Dockerfile `
  -t "$ECR/dev/api-gateway:$TAG" `
  -t "$ECR/dev/auth-service:$TAG" `
  -t "$ECR/dev/catalog-service:$TAG" `
  -t "$ECR/dev/booking-service:$TAG" `
  -t "$ECR/dev/checkin-service:$TAG" `
  -t "$ECR/dev/notification-service:$TAG" `
  -t "$ECR/dev/waiting-room-service:$TAG" `
  --push C:\DA\app\backend
```

### 4.2 Cập nhật `kustomization.yaml`, Tạo `ticketstage-secrets` & Apply Kubernetes

1. Lấy domain CloudFront mới từ `03-storage` và cập nhật `FRONTEND_URL`, `PUBLIC_API_URL`, `newTag` trong `C:\DA\infra\k8s\overlays\dev\kustomization.yaml`:
```powershell
$CF_DOMAIN = (terraform -chdir="$INFRA_TF\layers\03-storage" output -raw cloudfront_domain_name)
Write-Host "CloudFront Domain: https://$CF_DOMAIN"
```

2. Tạo namespace & nạp `Secret/ticketstage-secrets` từ các biến môi trường (hoặc đọc trực tiếp từ AWS Secrets Manager):
```powershell
kubectl create namespace ticketstage --dry-run=client -o yaml | kubectl apply -f -

$INTERNAL_KEY  = -join ((1..32) | ForEach-Object { "{0:x2}" -f (Get-Random -Maximum 256) })
$WR_SECRET     = -join ((1..32) | ForEach-Object { "{0:x2}" -f (Get-Random -Maximum 256) })
$HASH_KEY      = -join ((1..32) | ForEach-Object { "{0:x2}" -f (Get-Random -Maximum 256) })
$FP_SECRET     = -join ((1..32) | ForEach-Object { "{0:x2}" -f (Get-Random -Maximum 256) })
$PASS_PEPPER   = -join ((1..32) | ForEach-Object { "{0:x2}" -f (Get-Random -Maximum 256) })
$BASE_URI      = $env:TF_VAR_mongodb_connection_string -replace '/[^/?]+(\?|$)', '/$1'

kubectl -n ticketstage create secret generic ticketstage-secrets `
  --from-literal="JWT_SECRET=$($env:TF_VAR_jwt_secret)" `
  --from-literal="INTERNAL_API_KEY=$INTERNAL_KEY" `
  --from-literal="SECRET_HASH_KEY=$HASH_KEY" `
  --from-literal="DEVICE_FINGERPRINT_SECRET=$FP_SECRET" `
  --from-literal="PASSWORD_PEPPER=$PASS_PEPPER" `
  --from-literal="WAITING_ROOM_TOKEN_SECRET=$WR_SECRET" `
  --from-literal="EVENT_BROKER_URL=$($env:TF_VAR_rabbitmq_url)" `
  --from-literal="RABBITMQ_URL=$($env:TF_VAR_rabbitmq_url)" `
  --from-literal="REDIS_URL=$($env:TF_VAR_redis_connection_url)" `
  --from-literal="MONGODB_URI=$($env:TF_VAR_mongodb_connection_string)" `
  --from-literal="AUTH_MONGODB_URI=$($BASE_URI -replace '\?', 'ticket-auth?')" `
  --from-literal="CATALOG_MONGODB_URI=$($BASE_URI -replace '\?', 'ticket-catalog?')" `
  --from-literal="BOOKING_MONGODB_URI=$($BASE_URI -replace '\?', 'ticket-booking?')" `
  --from-literal="CHECKIN_MONGODB_URI=$($BASE_URI -replace '\?', 'ticket-checkin?')" `
  --from-literal="NOTIFICATION_MONGODB_URI=$($BASE_URI -replace '\?', 'ticket-notification?')" `
  --dry-run=client -o yaml | kubectl apply -f -
```

3. Apply toàn bộ K8s manifests (`Deployments`, `Services`, `HPA`, `PDB`, `NetworkPolicies`, `Ingress`):
```powershell
kubectl apply -k C:\DA\infra\k8s\overlays\dev
kubectl -n ticketstage get pods,svc,ingress,hpa
```

Chờ `kubectl -n ticketstage get ingress ticketstage-api` xuất hiện cột `ADDRESS` (DNS của AWS ALB).

### 4.3 Seed dữ liệu mẫu vào MongoDB
- **Nếu dùng MongoDB Self-hosted trên EC2 (`mongodb_mode = "ec2"`):** Vì EC2 nằm trong Private Subnet (không public ra Internet), chạy seed trực tiếp từ trong một pod `catalog-service` (hoặc pod tạm trong namespace `ticketstage`) đã có sẵn `*_MONGODB_URI` từ `ticketstage-secrets`:
```powershell
kubectl -n ticketstage exec deploy/catalog-service -- node /app/scripts/seedMicroservices.js
```
- **Nếu dùng MongoDB Atlas (`mongodb_mode = "atlas"`):** Thêm IP máy local vào MongoDB Atlas Network Access rồi chạy:
```powershell
Push-Location C:\DA\app\backend
node scripts/seedMicroservices.js
Pop-Location
```

---

## 5. Bước 4 — Build Frontend & Cấu hình S3 + CloudFront OAC + ALB Origin

1. Build React/Vite frontend với API đi qua cùng domain CloudFront (`/api`):
```powershell
Push-Location C:\DA\app\frontend
$env:VITE_API_URL = "/api"
$env:VITE_ALLOW_MOCK_PAYMENT = "true"
npm ci
npm run build
Pop-Location
```

2. Upload lên S3 với `--sse AES256` (tránh lỗi `403 AccessDenied` giữa CloudFront và KMS):
```powershell
$S3_BUCKET = "dev-frontend-916718108125"
aws s3 sync C:\DA\app\frontend\dist "s3://$S3_BUCKET/" --delete --sse AES256 --region $REGION --profile location-app
```

3. Cấu hình **CloudFront OAC** và thêm **Origin thứ 2 trỏ về AWS ALB** cho 2 behavior `/api/*` và `/health/*`:
   - Tạo CloudFront Origin Access Control (`sigv4`, `always`, `s3`) và gắn vào S3 origin (bỏ OAI cũ).
   - Cập nhật S3 Bucket Policy cho phép `cloudfront.amazonaws.com` thực hiện `s3:GetObject` với điều kiện `AWS:SourceArn = arn:aws:cloudfront::916718108125:distribution/<DIST_ID>`.
   - Thêm Custom Origin trỏ tới DNS của ALB (`HTTPPort: 80`, `OriginProtocolPolicy: http-only`), thêm CacheBehavior `/api/*` và `/health/*` với `CachingDisabled` (`4135ea2d-6df8-44a3-9df3-4b5a84be39ad`) và `AllViewer` (`216adef6-5c7f-47e4-b989-5492eafa07d3`).
   - Invalidate CloudFront cache (`/*`):
```powershell
$DIST_ID = (terraform -chdir="$INFRA_TF\layers\03-storage" output -raw cloudfront_distribution_id)
aws cloudfront create-invalidation --distribution-id $DIST_ID --paths "/*" --profile location-app
```

---

## 6. Bước 5 — Kiểm tra hoạt động (Smoke Test) & Load Test

```powershell
# Kiểm tra Frontend + Backend qua CloudFront
curl.exe -I "https://$CF_DOMAIN/"
curl.exe "https://$CF_DOMAIN/health/ready"
curl.exe "https://$CF_DOMAIN/api/events"
```

Chạy bộ kiểm thử Waiting Room & Chống Oversell (`LOAD-001` → `LOAD-004`):
- Chuẩn bị fixture tách biệt: `node C:\DA\app\backend\scripts\prepareHotSaleLoadTest.js`
- Test kịch bản: `WR-001`, `WR-002`, `WR-005` (token 1 lần → `201` + `409`), `WR-006` (token giả mạo → `403`), `LOAD-003` (reserve/release tồn kho khớp 100%), `LOAD-004` (`1.000` req tranh `100` vé → `0` oversell).

---

## 7. Quy trình Dọn dẹp (`Destroy`) An toàn để Tiết kiệm Chi phí

Khi cần tắt toàn bộ môi trường `dev`, **luôn làm theo đúng thứ tự sau** để tránh lỗi kẹt ENI/Security Group/S3 không rỗng:

1. **Xóa workload trên Kubernetes trước** (để ALB Controller tự xóa ALB + Target Group + SG, và EBS CSI tự xóa ổ đĩa):
   ```powershell
   kubectl delete ingress --all -n ticketstage --ignore-not-found
   kubectl delete namespace ticketstage --ignore-not-found
   # Chờ ~30–60s cho AWS ALB và EBS volumes tự biến mất
   ```
2. **Gỡ rule Security Group đã mở tay** (nếu có: EKS Cluster SG → Redis `6379` và MQ `5671-5672`), và **xóa toàn bộ object/versions trong S3 bucket** `dev-frontend-916718108125` + `dev-frontend-logs-916718108125`, xóa ảnh ECR nếu repo không bật `force_delete`.
3. **Chạy `terraform destroy` ngược thứ tự tầng:**
   `04-observability` → `03-storage` → `02-data` → `01-kubernetes` → `00-networking`.
4. **Dọn CloudFront OAC tạo tay** (nếu Terraform không quản lý) và **xóa API Key tạm trên MongoDB Atlas**.
5. **Kiểm tra lại AWS Console/CLI** đảm bảo 0 EKS cluster, 0 EC2 của `dev-eks` *(không đụng máy chủ khác như `location-app-server`)*, 0 NAT Gateway, 0 ALB, 0 ElastiCache, 0 Amazon MQ, 0 EBS volume mồ côi.
6. **Giữ lại** S3 bucket `ticketstage-tfstate-916718108125-ap2` và DynamoDB `ticketstage-terraform-locks-ap2` cho lần deploy kế tiếp.

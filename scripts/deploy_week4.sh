#!/usr/bin/env bash
# Script triển khai Tuần 4 bằng CloudFormation IaC (dùng sẵn LabRole, không tạo IAM role/user mới)
# Nâng cấp Tuần 4:
#   - API Gateway throttling Rate=5/s, Burst=10 (khớp giới hạn Learner Lab: Lambda <= 10 concurrency)
#   - Lưu mã upload demo vào AWS SSM Parameter Store (SecureString), tự động fallback env nếu Lab chặn SSM
#   - Tag đầy đủ Project=ImageSharingCapstone & Owner=24110200-24110330
set -euo pipefail

REGION="us-east-1"
PROJECT_TAG="ImageSharingCapstone"
OWNER_TAG="24110200-24110330"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
BUILD_DIR="${ROOT_DIR}/build"
TEMPLATE_FILE="${ROOT_DIR}/infra/template.yaml"
STATE_FILE="${SCRIPT_DIR}/deploy_state.env"

echo "=== [1/8] Kiểm tra danh tính AWS và thời gian hiện tại (UTC+07) ==="
ACCOUNT_ID="$(aws sts get-caller-identity --region "$REGION" --query Account --output text)"
NOW_VN="$(TZ=Asia/Ho_Chi_Minh date '+%Y-%m-%d %H:%M:%S UTC+07')"
echo "Account ID : ${ACCOUNT_ID}"
echo "Region     : ${REGION}"
echo "Thời gian  : ${NOW_VN}"

if LAB_ROLE_ARN="$(aws iam get-role --role-name LabRole --query Role.Arn --output text 2>/dev/null)"; then
  echo "LabRole ARN: ${LAB_ROLE_ARN}"
else
  LAB_ROLE_ARN="arn:aws:iam::${ACCOUNT_ID}:role/LabRole"
  echo "Dùng LabRole mặc định: ${LAB_ROLE_ARN}"
fi

SUFFIX="${SUFFIX:-$(date +%m%d%H%M)}"
UPLOAD_ACCESS_CODE="${UPLOAD_ACCESS_CODE:-$(openssl rand -hex 8)}"
UPLOAD_CODE_PARAM_NAME="/isc/${SUFFIX}/upload-access-code"

STACK_NAME="isc-stack-${SUFFIX}"
ARTIFACT_BUCKET="isc-artifacts-${ACCOUNT_ID}-${SUFFIX}"
MEDIA_BUCKET="isc-media-${ACCOUNT_ID}-${SUFFIX}"
FRONTEND_BUCKET="isc-web-${ACCOUNT_ID}-${SUFFIX}"
TABLE_NAME="isc-images-${SUFFIX}"
API_LAMBDA_NAME="isc-api-${SUFFIX}"
WORKER_LAMBDA_NAME="isc-worker-${SUFFIX}"
API_NAME="isc-http-api-${SUFFIX}"
DASHBOARD_NAME="isc-dashboard-${SUFFIX}"
API_ACCESS_LOG_GROUP="/aws/apigateway/${API_NAME}"
FRONTEND_HTTPS_URL="https://${FRONTEND_BUCKET}.s3.${REGION}.amazonaws.com/index.html"
FRONTEND_WEBSITE_URL="http://${FRONTEND_BUCKET}.s3-website-${REGION}.amazonaws.com"
ALLOWED_ORIGINS="https://${FRONTEND_BUCKET}.s3.${REGION}.amazonaws.com,http://${FRONTEND_BUCKET}.s3-website-${REGION}.amazonaws.com"

echo "CORS Origins: ${ALLOWED_ORIGINS}"

echo "=== [2/8] Lưu mã upload demo vào AWS SSM Parameter Store (SecureString) ==="
SSM_MODE="ssm-securestring"
CFN_UPLOAD_CODE=""
CFN_PARAM_NAME="$UPLOAD_CODE_PARAM_NAME"
if aws ssm put-parameter \
  --region "$REGION" \
  --name "$UPLOAD_CODE_PARAM_NAME" \
  --value "$UPLOAD_ACCESS_CODE" \
  --type SecureString \
  --overwrite \
  --tags "Key=Project,Value=${PROJECT_TAG}" "Key=Owner,Value=${OWNER_TAG}" >/dev/null 2>&1; then
  echo "SSM Parameter Store (SecureString) thành công: ${UPLOAD_CODE_PARAM_NAME}"
elif aws ssm put-parameter \
  --region "$REGION" \
  --name "$UPLOAD_CODE_PARAM_NAME" \
  --value "$UPLOAD_ACCESS_CODE" \
  --type String \
  --overwrite \
  --tags "Key=Project,Value=${PROJECT_TAG}" "Key=Owner,Value=${OWNER_TAG}" >/dev/null 2>&1; then
  SSM_MODE="ssm-string"
  echo "SSM Parameter Store (String, fallback do KMS) thành công: ${UPLOAD_CODE_PARAM_NAME}"
else
  SSM_MODE="env-fallback"
  CFN_UPLOAD_CODE="$UPLOAD_ACCESS_CODE"
  CFN_PARAM_NAME=""
  UPLOAD_CODE_PARAM_NAME=""
  echo "Cảnh báo: Learner Lab hạn chế quyền SSM PutParameter. Dùng fallback NoEcho Env Var."
fi

echo "=== [3/8] Đóng gói Lambda API và Lambda Worker (kèm Pillow Linux wheel) ==="
rm -rf "$BUILD_DIR"
mkdir -p "${BUILD_DIR}/api_pkg" "${BUILD_DIR}/worker_pkg"

cp "${ROOT_DIR}/lambda/common.py" "${ROOT_DIR}/lambda/api_handler.py" "${BUILD_DIR}/api_pkg/"
(cd "${BUILD_DIR}/api_pkg" && zip -qr "${BUILD_DIR}/lambda_api.zip" .)

python3 -m pip install --quiet \
  --platform manylinux2014_x86_64 \
  --implementation cp \
  --python-version 3.13 \
  --only-binary=:all: \
  Pillow -t "${BUILD_DIR}/worker_pkg"
cp "${ROOT_DIR}/lambda/common.py" "${ROOT_DIR}/lambda/worker_handler.py" "${BUILD_DIR}/worker_pkg/"
(cd "${BUILD_DIR}/worker_pkg" && zip -qr "${BUILD_DIR}/lambda_worker.zip" .)

API_ZIP_KEY="releases/${SUFFIX}/lambda_api.zip"
WORKER_ZIP_KEY="releases/${SUFFIX}/lambda_worker.zip"

echo "=== [4/8] Tạo S3 artifact bucket tạm và tải 2 gói zip ==="
aws s3api create-bucket --bucket "$ARTIFACT_BUCKET" --region "$REGION" >/dev/null
aws s3api put-public-access-block --bucket "$ARTIFACT_BUCKET" \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
aws s3api put-bucket-tagging --bucket "$ARTIFACT_BUCKET" \
  --tagging "TagSet=[{Key=Project,Value=${PROJECT_TAG}},{Key=Owner,Value=${OWNER_TAG}}]"
aws s3 cp "${BUILD_DIR}/lambda_api.zip" "s3://${ARTIFACT_BUCKET}/${API_ZIP_KEY}" --region "$REGION" >/dev/null
aws s3 cp "${BUILD_DIR}/lambda_worker.zip" "s3://${ARTIFACT_BUCKET}/${WORKER_ZIP_KEY}" --region "$REGION" >/dev/null
echo "Artifact Bucket: ${ARTIFACT_BUCKET}"

echo "=== [5/8] Xác thực và triển khai CloudFormation Stack ${STACK_NAME} ==="
aws cloudformation validate-template --template-body "file://${TEMPLATE_FILE}" --region "$REGION" >/dev/null
echo "Template hợp lệ: ${TEMPLATE_FILE}"

DEPLOY_MODE="cfn"
API_ACCESS_LOGS_ENABLED="true"
if aws cloudformation deploy \
  --region "$REGION" \
  --stack-name "$STACK_NAME" \
  --template-file "$TEMPLATE_FILE" \
  --no-fail-on-empty-changeset \
  --parameter-overrides \
    "Suffix=${SUFFIX}" \
    "LabRoleArn=${LAB_ROLE_ARN}" \
    "UploadAccessCode=${CFN_UPLOAD_CODE}" \
    "UploadCodeParamName=${CFN_PARAM_NAME}" \
    "AllowedOrigins=${ALLOWED_ORIGINS}" \
    "ArtifactBucket=${ARTIFACT_BUCKET}" \
    "ApiZipKey=${API_ZIP_KEY}" \
    "WorkerZipKey=${WORKER_ZIP_KEY}" \
    "ProjectTag=${PROJECT_TAG}" \
    "OwnerTag=${OWNER_TAG}" \
    "EnableApiAccessLogs=true"; then
  echo "Triển khai CloudFormation thành công (Access Logs: true, SSM_MODE: ${SSM_MODE})."
else
  echo "Cảnh báo: Thử lại CloudFormation với EnableApiAccessLogs=false..."
  aws cloudformation delete-stack --stack-name "$STACK_NAME" --region "$REGION" >/dev/null 2>&1 || true
  aws cloudformation wait stack-delete-complete --stack-name "$STACK_NAME" --region "$REGION" >/dev/null 2>&1 || true
  aws cloudformation deploy \
    --region "$REGION" \
    --stack-name "$STACK_NAME" \
    --template-file "$TEMPLATE_FILE" \
    --no-fail-on-empty-changeset \
    --parameter-overrides \
      "Suffix=${SUFFIX}" \
      "LabRoleArn=${LAB_ROLE_ARN}" \
      "UploadAccessCode=${CFN_UPLOAD_CODE}" \
      "UploadCodeParamName=${CFN_PARAM_NAME}" \
      "AllowedOrigins=${ALLOWED_ORIGINS}" \
      "ArtifactBucket=${ARTIFACT_BUCKET}" \
      "ApiZipKey=${API_ZIP_KEY}" \
      "WorkerZipKey=${WORKER_ZIP_KEY}" \
      "ProjectTag=${PROJECT_TAG}" \
      "OwnerTag=${OWNER_TAG}" \
      "EnableApiAccessLogs=false"
  API_ACCESS_LOGS_ENABLED="false"
  echo "Triển khai CloudFormation thành công (Access Logs: false)."
fi

API_ID="$(aws cloudformation describe-stacks --stack-name "$STACK_NAME" --region "$REGION" \
  --query "Stacks[0].Outputs[?OutputKey=='ApiId'].OutputValue" --output text)"
API_ENDPOINT="$(aws cloudformation describe-stacks --stack-name "$STACK_NAME" --region "$REGION" \
  --query "Stacks[0].Outputs[?OutputKey=='ApiEndpoint'].OutputValue" --output text)"
WORKER_LAMBDA_ARN="$(aws lambda get-function --function-name "$WORKER_LAMBDA_NAME" --region "$REGION" \
  --query Configuration.FunctionArn --output text)"

echo "=== [6/8] Gắn S3 Event Notification (prefix originals/) cho Lambda Worker ==="
aws s3api put-bucket-notification-configuration --bucket "$MEDIA_BUCKET" \
  --notification-configuration "{
    \"LambdaFunctionConfigurations\": [
      {
        \"Id\": \"TriggerWorkerOnOriginals\",
        \"LambdaFunctionArn\": \"${WORKER_LAMBDA_ARN}\",
        \"Events\": [\"s3:ObjectCreated:*\"],
        \"Filter\": {
          \"Key\": {
            \"FilterRules\": [
              {\"Name\": \"prefix\", \"Value\": \"originals/\"}
            ]
          }
        }
      }
    ]
  }"

echo "=== [7/8] Đồng bộ giao diện Frontend lên S3 ==="
aws s3 sync "${ROOT_DIR}/frontend" "s3://${FRONTEND_BUCKET}/" --delete --region "$REGION" >/dev/null

echo "=== [8/8] Lưu trạng thái phiên triển khai Tuần 4 (chmod 600, không in bí mật) ==="
cat > "$STATE_FILE" <<EOF
DEPLOY_MODE=${DEPLOY_MODE}
SSM_MODE=${SSM_MODE}
UPLOAD_CODE_PARAM_NAME=${UPLOAD_CODE_PARAM_NAME}
API_ACCESS_LOGS_ENABLED=${API_ACCESS_LOGS_ENABLED}
REGION=${REGION}
ACCOUNT_ID=${ACCOUNT_ID}
SUFFIX=${SUFFIX}
STACK_NAME=${STACK_NAME}
ARTIFACT_BUCKET=${ARTIFACT_BUCKET}
MEDIA_BUCKET=${MEDIA_BUCKET}
FRONTEND_BUCKET=${FRONTEND_BUCKET}
FRONTEND_HTTPS_URL=${FRONTEND_HTTPS_URL}
FRONTEND_WEBSITE_URL=${FRONTEND_WEBSITE_URL}
TABLE_NAME=${TABLE_NAME}
API_LAMBDA_NAME=${API_LAMBDA_NAME}
WORKER_LAMBDA_NAME=${WORKER_LAMBDA_NAME}
API_NAME=${API_NAME}
API_ID=${API_ID}
API_ENDPOINT=${API_ENDPOINT}
DASHBOARD_NAME=${DASHBOARD_NAME}
API_ACCESS_LOG_GROUP=${API_ACCESS_LOG_GROUP}
ALLOWED_ORIGINS=${ALLOWED_ORIGINS}
UPLOAD_ACCESS_CODE=${UPLOAD_ACCESS_CODE}
EOF
chmod 600 "$STATE_FILE"

echo ""
echo "=== TRIỂN KHAI TUẦN 4 THÀNH CÔNG (${DEPLOY_MODE}) ==="
echo "Stack Name     : ${STACK_NAME}"
echo "API Endpoint   : ${API_ENDPOINT}"
echo "Frontend HTTPS : ${FRONTEND_HTTPS_URL}"
echo "SSM Mode       : ${SSM_MODE} (${UPLOAD_CODE_PARAM_NAME:-env-fallback})"
echo "Throttling     : Rate=5/s, Burst=10 (Lambda <= 10 concurrency)"
echo "DynamoDB       : ${TABLE_NAME}"
echo "Media Bucket   : ${MEDIA_BUCKET}"
echo "Dashboard      : ${DASHBOARD_NAME}"
echo "Đã lưu cấu hình phiên vào: ${STATE_FILE} (đã ẩn mã demo)."

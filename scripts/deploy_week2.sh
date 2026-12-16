#!/usr/bin/env bash
# Script triển khai toàn bộ hạ tầng Tuần 2 trên AWS Academy Learner Lab (us-east-1, LabRole)
set -euo pipefail

REGION="us-east-1"
PROJECT_TAG="ImageSharingCapstone"
OWNER_TAG="24110200-24110330"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
BUILD_DIR="${ROOT_DIR}/build"
STATE_FILE="${SCRIPT_DIR}/deploy_state.env"

echo "=== [1/8] Kiểm tra danh tính AWS và thời gian hiện tại (UTC+07) ==="
ACCOUNT_ID="$(aws sts get-caller-identity --region "$REGION" --query Account --output text)"
NOW_VN="$(TZ=Asia/Ho_Chi_Minh date '+%Y-%m-%d %H:%M:%S UTC+07')"
echo "Account ID : ${ACCOUNT_ID}"
echo "Region     : ${REGION}"
echo "Thời gian  : ${NOW_VN}"

# Lấy ARN của LabRole có sẵn (không tạo IAM role mới trong Learner Lab)
if LAB_ROLE_ARN="$(aws iam get-role --role-name LabRole --query Role.Arn --output text 2>/dev/null)"; then
  echo "LabRole ARN: ${LAB_ROLE_ARN}"
else
  LAB_ROLE_ARN="arn:aws:iam::${ACCOUNT_ID}:role/LabRole"
  echo "Dùng LabRole mặc định: ${LAB_ROLE_ARN}"
fi

SUFFIX="${SUFFIX:-$(date +%m%d%H%M)}"
UPLOAD_ACCESS_CODE="${UPLOAD_ACCESS_CODE:-$(openssl rand -hex 8)}"

MEDIA_BUCKET="isc-media-${ACCOUNT_ID}-${SUFFIX}"
FRONTEND_BUCKET="isc-web-${ACCOUNT_ID}-${SUFFIX}"
TABLE_NAME="isc-images-${SUFFIX}"
API_LAMBDA_NAME="isc-api-${SUFFIX}"
WORKER_LAMBDA_NAME="isc-worker-${SUFFIX}"
API_NAME="isc-http-api-${SUFFIX}"

echo "=== [2/8] Tạo S3 Media Bucket (riêng tư, Versioning, SSE-S3, CORS) ==="
aws s3api create-bucket --bucket "$MEDIA_BUCKET" --region "$REGION" >/dev/null
aws s3api put-public-access-block --bucket "$MEDIA_BUCKET" \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
aws s3api put-bucket-versioning --bucket "$MEDIA_BUCKET" \
  --versioning-configuration Status=Enabled
aws s3api put-bucket-encryption --bucket "$MEDIA_BUCKET" \
  --server-side-encryption-configuration \
  '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
aws s3api put-bucket-cors --bucket "$MEDIA_BUCKET" --cors-configuration '{
  "CORSRules": [
    {
      "AllowedHeaders": ["*"],
      "AllowedMethods": ["POST", "GET", "HEAD"],
      "AllowedOrigins": ["*"],
      "ExposeHeaders": ["ETag"],
      "MaxAgeSeconds": 300
    }
  ]
}'
aws s3api put-bucket-tagging --bucket "$MEDIA_BUCKET" \
  --tagging "TagSet=[{Key=Project,Value=${PROJECT_TAG}},{Key=Owner,Value=${OWNER_TAG}}]"
echo "Media Bucket: ${MEDIA_BUCKET}"

echo "=== [3/8] Tạo S3 Frontend Bucket và đồng bộ giao diện web ==="
aws s3api create-bucket --bucket "$FRONTEND_BUCKET" --region "$REGION" >/dev/null
aws s3api put-public-access-block --bucket "$FRONTEND_BUCKET" \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=false,RestrictPublicBuckets=false
aws s3api put-bucket-website --bucket "$FRONTEND_BUCKET" \
  --website-configuration '{"IndexDocument":{"Suffix":"index.html"}}'
aws s3api put-bucket-policy --bucket "$FRONTEND_BUCKET" --policy "{
  \"Version\": \"2012-10-17\",
  \"Statement\": [
    {
      \"Sid\": \"PublicReadFrontend\",
      \"Effect\": \"Allow\",
      \"Principal\": \"*\",
      \"Action\": \"s3:GetObject\",
      \"Resource\": \"arn:aws:s3:::${FRONTEND_BUCKET}/*\"
    }
  ]
}"
aws s3api put-bucket-tagging --bucket "$FRONTEND_BUCKET" \
  --tagging "TagSet=[{Key=Project,Value=${PROJECT_TAG}},{Key=Owner,Value=${OWNER_TAG}}]"
aws s3 sync "${ROOT_DIR}/frontend" "s3://${FRONTEND_BUCKET}/" --delete --region "$REGION" >/dev/null
FRONTEND_URL="http://${FRONTEND_BUCKET}.s3-website-${REGION}.amazonaws.com"
echo "Frontend URL: ${FRONTEND_URL}"

echo "=== [4/8] Tạo bảng DynamoDB Single-Table (PK/SK, PAY_PER_REQUEST) ==="
aws dynamodb create-table \
  --table-name "$TABLE_NAME" \
  --region "$REGION" \
  --attribute-definitions AttributeName=PK,AttributeType=S AttributeName=SK,AttributeType=S \
  --key-schema AttributeName=PK,KeyType=HASH AttributeName=SK,KeyType=RANGE \
  --billing-mode PAY_PER_REQUEST \
  --tags Key=Project,Value="$PROJECT_TAG" Key=Owner,Value="$OWNER_TAG" >/dev/null
aws dynamodb wait table-exists --table-name "$TABLE_NAME" --region "$REGION"
echo "DynamoDB Table: ${TABLE_NAME}"

echo "=== [5/8] Đóng gói Lambda API và Lambda Worker (kèm Pillow Linux wheel) ==="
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

echo "=== [6/8] Tạo 2 hàm AWS Lambda gắn LabRole ==="
aws lambda create-function \
  --function-name "$API_LAMBDA_NAME" \
  --region "$REGION" \
  --runtime python3.13 \
  --role "$LAB_ROLE_ARN" \
  --handler api_handler.lambda_handler \
  --zip-file "fileb://${BUILD_DIR}/lambda_api.zip" \
  --timeout 15 \
  --memory-size 256 \
  --environment "Variables={TABLE_NAME=${TABLE_NAME},MEDIA_BUCKET=${MEDIA_BUCKET},UPLOAD_ACCESS_CODE=${UPLOAD_ACCESS_CODE},ALLOWED_ORIGIN=*}" \
  --tags "Project=${PROJECT_TAG},Owner=${OWNER_TAG}" >/dev/null

aws lambda create-function \
  --function-name "$WORKER_LAMBDA_NAME" \
  --region "$REGION" \
  --runtime python3.13 \
  --role "$LAB_ROLE_ARN" \
  --handler worker_handler.lambda_handler \
  --zip-file "fileb://${BUILD_DIR}/lambda_worker.zip" \
  --timeout 60 \
  --memory-size 512 \
  --environment "Variables={TABLE_NAME=${TABLE_NAME}}" \
  --tags "Project=${PROJECT_TAG},Owner=${OWNER_TAG}" >/dev/null

aws lambda wait function-active-v2 --function-name "$API_LAMBDA_NAME" --region "$REGION"
aws lambda wait function-active-v2 --function-name "$WORKER_LAMBDA_NAME" --region "$REGION"

API_LAMBDA_ARN="$(aws lambda get-function --function-name "$API_LAMBDA_NAME" --region "$REGION" --query Configuration.FunctionArn --output text)"
WORKER_LAMBDA_ARN="$(aws lambda get-function --function-name "$WORKER_LAMBDA_NAME" --region "$REGION" --query Configuration.FunctionArn --output text)"

echo "=== [7/8] Gắn S3 Event Notification (prefix originals/) cho Lambda Worker ==="
aws lambda add-permission \
  --function-name "$WORKER_LAMBDA_NAME" \
  --region "$REGION" \
  --statement-id "AllowS3InvokeWorker" \
  --action "lambda:InvokeFunction" \
  --principal s3.amazonaws.com \
  --source-arn "arn:aws:s3:::${MEDIA_BUCKET}" \
  --source-account "$ACCOUNT_ID" >/dev/null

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

echo "=== [8/8] Tạo API Gateway HTTP API v2 + 3 routes + CORS ==="
API_ID="$(aws apigatewayv2 create-api \
  --region "$REGION" \
  --name "$API_NAME" \
  --protocol-type HTTP \
  --cors-configuration '{"AllowOrigins":["*"],"AllowMethods":["GET","POST","OPTIONS"],"AllowHeaders":["Content-Type","X-Upload-Code"],"MaxAge":300}' \
  --tags "Project=${PROJECT_TAG},Owner=${OWNER_TAG}" \
  --query ApiId --output text)"

INTEGRATION_ID="$(aws apigatewayv2 create-integration \
  --region "$REGION" \
  --api-id "$API_ID" \
  --integration-type AWS_PROXY \
  --integration-uri "$API_LAMBDA_ARN" \
  --payload-format-version 2.0 \
  --query IntegrationId --output text)"

for ROUTE_KEY in "POST /uploads" "GET /images" "GET /images/{id}"; do
  aws apigatewayv2 create-route \
    --region "$REGION" \
    --api-id "$API_ID" \
    --route-key "$ROUTE_KEY" \
    --target "integrations/${INTEGRATION_ID}" >/dev/null
done

aws apigatewayv2 create-stage \
  --region "$REGION" \
  --api-id "$API_ID" \
  --stage-name '$default' \
  --auto-deploy >/dev/null

aws lambda add-permission \
  --function-name "$API_LAMBDA_NAME" \
  --region "$REGION" \
  --statement-id "AllowHttpApiInvoke" \
  --action "lambda:InvokeFunction" \
  --principal apigateway.amazonaws.com \
  --source-arn "arn:aws:execute-api:${REGION}:${ACCOUNT_ID}:${API_ID}/*/*" >/dev/null

API_ENDPOINT="https://${API_ID}.execute-api.${REGION}.amazonaws.com"

cat > "$STATE_FILE" <<EOF
REGION=${REGION}
ACCOUNT_ID=${ACCOUNT_ID}
SUFFIX=${SUFFIX}
MEDIA_BUCKET=${MEDIA_BUCKET}
FRONTEND_BUCKET=${FRONTEND_BUCKET}
FRONTEND_URL=${FRONTEND_URL}
TABLE_NAME=${TABLE_NAME}
API_LAMBDA_NAME=${API_LAMBDA_NAME}
WORKER_LAMBDA_NAME=${WORKER_LAMBDA_NAME}
API_ID=${API_ID}
API_ENDPOINT=${API_ENDPOINT}
UPLOAD_ACCESS_CODE=${UPLOAD_ACCESS_CODE}
EOF
chmod 600 "$STATE_FILE"

echo ""
echo "=== TRIỂN KHAI TUẦN 2 THÀNH CÔNG ==="
echo "API Endpoint : ${API_ENDPOINT}"
echo "Frontend URL : ${FRONTEND_URL}"
echo "DynamoDB     : ${TABLE_NAME}"
echo "Media Bucket : ${MEDIA_BUCKET}"
echo "Đã lưu cấu hình phiên (bao gồm mã upload demo) vào: ${STATE_FILE}"

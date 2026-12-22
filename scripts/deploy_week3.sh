#!/usr/bin/env bash
# Script triển khai Tuần 3 bằng CloudFormation IaC (có fallback CLI an toàn cho Learner Lab)
# Sử dụng sẵn LabRole, gắn tag Project/Owner, siết CORS chặt, bật API throttling,
# tạo 4 CloudWatch Alarms và 1 CloudWatch Dashboard.
set -euo pipefail

REGION="us-east-1"
PROJECT_TAG="ImageSharingCapstone"
OWNER_TAG="24110200-24110330"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
BUILD_DIR="${ROOT_DIR}/build"
TEMPLATE_FILE="${ROOT_DIR}/infra/template.yaml"
STATE_FILE="${SCRIPT_DIR}/deploy_state.env"

echo "=== [1/7] Kiểm tra danh tính AWS và thời gian hiện tại (UTC+07) ==="
ACCOUNT_ID="$(aws sts get-caller-identity --region "$REGION" --query Account --output text)"
NOW_VN="$(TZ=Asia/Ho_Chi_Minh date '+%Y-%m-%d %H:%M:%S UTC+07')"
echo "Account ID : ${ACCOUNT_ID}"
echo "Region     : ${REGION}"
echo "Thời gian  : ${NOW_VN}"

# Lấy ARN của LabRole có sẵn (tuyệt đối không tạo IAM user/role mới)
if LAB_ROLE_ARN="$(aws iam get-role --role-name LabRole --query Role.Arn --output text 2>/dev/null)"; then
  echo "LabRole ARN: ${LAB_ROLE_ARN}"
else
  LAB_ROLE_ARN="arn:aws:iam::${ACCOUNT_ID}:role/LabRole"
  echo "Dùng LabRole mặc định: ${LAB_ROLE_ARN}"
fi

SUFFIX="${SUFFIX:-$(date +%m%d%H%M)}"
UPLOAD_ACCESS_CODE="${UPLOAD_ACCESS_CODE:-$(openssl rand -hex 8)}"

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

echo "=== [2/7] Đóng gói Lambda API và Lambda Worker (kèm Pillow Linux wheel) ==="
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

echo "=== [3/7] Tạo S3 artifact bucket tạm và tải 2 gói zip ==="
aws s3api create-bucket --bucket "$ARTIFACT_BUCKET" --region "$REGION" >/dev/null
aws s3api put-public-access-block --bucket "$ARTIFACT_BUCKET" \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
aws s3api put-bucket-tagging --bucket "$ARTIFACT_BUCKET" \
  --tagging "TagSet=[{Key=Project,Value=${PROJECT_TAG}},{Key=Owner,Value=${OWNER_TAG}}]"
aws s3 cp "${BUILD_DIR}/lambda_api.zip" "s3://${ARTIFACT_BUCKET}/${API_ZIP_KEY}" --region "$REGION" >/dev/null
aws s3 cp "${BUILD_DIR}/lambda_worker.zip" "s3://${ARTIFACT_BUCKET}/${WORKER_ZIP_KEY}" --region "$REGION" >/dev/null
echo "Artifact Bucket: ${ARTIFACT_BUCKET}"

# Hàm phụ tạo 4 CloudWatch Alarms và 1 Dashboard khi fallback sang AWS CLI
create_cloudwatch_resources_cli() {
  echo "Tạo 4 CloudWatch Alarms (Errors & Throttles cho 2 Lambda)..."
  for pair in \
    "isc-alarm-api-errors-${SUFFIX}:${API_LAMBDA_NAME}:Errors:Lambda API errors >= 1" \
    "isc-alarm-api-throttles-${SUFFIX}:${API_LAMBDA_NAME}:Throttles:Lambda API throttles >= 1" \
    "isc-alarm-worker-errors-${SUFFIX}:${WORKER_LAMBDA_NAME}:Errors:Lambda Worker errors >= 1" \
    "isc-alarm-worker-throttles-${SUFFIX}:${WORKER_LAMBDA_NAME}:Throttles:Lambda Worker throttles >= 1"
  do
    IFS=':' read -r alarm_name fn_name metric_name desc <<< "$pair"
    aws cloudwatch put-metric-alarm \
      --region "$REGION" \
      --alarm-name "$alarm_name" \
      --alarm-description "$desc" \
      --namespace AWS/Lambda \
      --metric-name "$metric_name" \
      --statistic Sum \
      --period 60 \
      --evaluation-periods 1 \
      --threshold 1 \
      --comparison-operator GreaterThanOrEqualToThreshold \
      --treat-missing-data notBreaching \
      --dimensions "Name=FunctionName,Value=${fn_name}" \
      --tags "Key=Project,Value=${PROJECT_TAG}" "Key=Owner,Value=${OWNER_TAG}"
  done

  echo "Tạo CloudWatch Dashboard ${DASHBOARD_NAME}..."
  local dashboard_body
  dashboard_body="$(cat <<JSON
{
  "widgets": [
    {
      "type": "metric", "x": 0, "y": 0, "width": 12, "height": 6,
      "properties": {
        "title": "Lambda Invocations & Errors",
        "region": "${REGION}", "stat": "Sum", "period": 60,
        "metrics": [
          ["AWS/Lambda", "Invocations", "FunctionName", "${API_LAMBDA_NAME}"],
          [".", "Errors", ".", "${API_LAMBDA_NAME}"],
          [".", "Invocations", ".", "${WORKER_LAMBDA_NAME}"],
          [".", "Errors", ".", "${WORKER_LAMBDA_NAME}"]
        ]
      }
    },
    {
      "type": "metric", "x": 12, "y": 0, "width": 12, "height": 6,
      "properties": {
        "title": "Lambda Duration (ms)",
        "region": "${REGION}", "period": 60,
        "metrics": [
          ["AWS/Lambda", "Duration", "FunctionName", "${API_LAMBDA_NAME}", {"stat": "Average"}],
          ["...", {"stat": "Maximum"}],
          ["AWS/Lambda", "Duration", "FunctionName", "${WORKER_LAMBDA_NAME}", {"stat": "Average"}],
          ["...", {"stat": "Maximum"}]
        ]
      }
    },
    {
      "type": "metric", "x": 0, "y": 6, "width": 12, "height": 6,
      "properties": {
        "title": "Lambda Throttles",
        "region": "${REGION}", "stat": "Sum", "period": 60,
        "metrics": [
          ["AWS/Lambda", "Throttles", "FunctionName", "${API_LAMBDA_NAME}"],
          [".", "Throttles", ".", "${WORKER_LAMBDA_NAME}"]
        ]
      }
    },
    {
      "type": "metric", "x": 12, "y": 6, "width": 12, "height": 6,
      "properties": {
        "title": "API Gateway Requests, 4XX, 5XX & Latency",
        "region": "${REGION}", "period": 60,
        "metrics": [
          ["AWS/ApiGateway", "Count", "ApiId", "${API_ID}", {"stat": "Sum"}],
          [".", "4xx", ".", "${API_ID}", {"stat": "Sum"}],
          [".", "5xx", ".", "${API_ID}", {"stat": "Sum"}],
          [".", "Latency", ".", "${API_ID}", {"stat": "Average"}]
        ]
      }
    },
    {
      "type": "alarm", "x": 0, "y": 12, "width": 24, "height": 4,
      "properties": {
        "title": "Lambda CloudWatch Alarms Status",
        "alarms": [
          "arn:aws:cloudwatch:${REGION}:${ACCOUNT_ID}:alarm:isc-alarm-api-errors-${SUFFIX}",
          "arn:aws:cloudwatch:${REGION}:${ACCOUNT_ID}:alarm:isc-alarm-api-throttles-${SUFFIX}",
          "arn:aws:cloudwatch:${REGION}:${ACCOUNT_ID}:alarm:isc-alarm-worker-errors-${SUFFIX}",
          "arn:aws:cloudwatch:${REGION}:${ACCOUNT_ID}:alarm:isc-alarm-worker-throttles-${SUFFIX}"
        ]
      }
    }
  ]
}
JSON
)"
  aws cloudwatch put-dashboard \
    --region "$REGION" \
    --dashboard-name "$DASHBOARD_NAME" \
    --dashboard-body "$dashboard_body" >/dev/null
}

# Hàm fallback dựng đầy đủ hạ tầng qua AWS CLI nếu Learner Lab hạn chế CloudFormation
deploy_via_cli_fallback() {
  echo "=== Fallback sang AWS CLI để dựng hạ tầng tương đương Tuần 3 ==="
  aws s3api create-bucket --bucket "$MEDIA_BUCKET" --region "$REGION" >/dev/null
  aws s3api put-public-access-block --bucket "$MEDIA_BUCKET" \
    --public-access-block-configuration \
    BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
  aws s3api put-bucket-versioning --bucket "$MEDIA_BUCKET" --versioning-configuration Status=Enabled
  aws s3api put-bucket-encryption --bucket "$MEDIA_BUCKET" \
    --server-side-encryption-configuration \
    '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
  ORIGINS_JSON="$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1].split(",")))' "$ALLOWED_ORIGINS")"
  aws s3api put-bucket-cors --bucket "$MEDIA_BUCKET" --cors-configuration "{
    \"CORSRules\": [{
      \"AllowedHeaders\": [\"*\"],
      \"AllowedMethods\": [\"POST\", \"GET\", \"HEAD\"],
      \"AllowedOrigins\": ${ORIGINS_JSON},
      \"ExposeHeaders\": [\"ETag\"],
      \"MaxAgeSeconds\": 300
    }]
  }"
  aws s3api put-bucket-tagging --bucket "$MEDIA_BUCKET" \
    --tagging "TagSet=[{Key=Project,Value=${PROJECT_TAG}},{Key=Owner,Value=${OWNER_TAG}}]"

  aws s3api create-bucket --bucket "$FRONTEND_BUCKET" --region "$REGION" >/dev/null
  aws s3api put-public-access-block --bucket "$FRONTEND_BUCKET" \
    --public-access-block-configuration \
    BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=false,RestrictPublicBuckets=false
  aws s3api put-bucket-website --bucket "$FRONTEND_BUCKET" \
    --website-configuration '{"IndexDocument":{"Suffix":"index.html"}}'
  aws s3api put-bucket-policy --bucket "$FRONTEND_BUCKET" --policy "{
    \"Version\": \"2012-10-17\",
    \"Statement\": [{
      \"Sid\": \"PublicReadFrontend\",
      \"Effect\": \"Allow\",
      \"Principal\": \"*\",
      \"Action\": \"s3:GetObject\",
      \"Resource\": \"arn:aws:s3:::${FRONTEND_BUCKET}/*\"
    }]
  }"
  aws s3api put-bucket-tagging --bucket "$FRONTEND_BUCKET" \
    --tagging "TagSet=[{Key=Project,Value=${PROJECT_TAG}},{Key=Owner,Value=${OWNER_TAG}}]"

  aws dynamodb create-table \
    --table-name "$TABLE_NAME" \
    --region "$REGION" \
    --attribute-definitions AttributeName=PK,AttributeType=S AttributeName=SK,AttributeType=S \
    --key-schema AttributeName=PK,KeyType=HASH AttributeName=SK,KeyType=RANGE \
    --billing-mode PAY_PER_REQUEST \
    --tags Key=Project,Value="$PROJECT_TAG" Key=Owner,Value="$OWNER_TAG" >/dev/null
  aws dynamodb wait table-exists --table-name "$TABLE_NAME" --region "$REGION"

  aws lambda create-function \
    --function-name "$API_LAMBDA_NAME" \
    --region "$REGION" \
    --runtime python3.13 \
    --role "$LAB_ROLE_ARN" \
    --handler api_handler.lambda_handler \
    --code "S3Bucket=${ARTIFACT_BUCKET},S3Key=${API_ZIP_KEY}" \
    --timeout 15 --memory-size 256 \
    --environment "Variables={TABLE_NAME=${TABLE_NAME},MEDIA_BUCKET=${MEDIA_BUCKET},UPLOAD_ACCESS_CODE=${UPLOAD_ACCESS_CODE},ALLOWED_ORIGINS=\"${ALLOWED_ORIGINS}\"}" \
    --tags "Project=${PROJECT_TAG},Owner=${OWNER_TAG}" >/dev/null

  aws lambda create-function \
    --function-name "$WORKER_LAMBDA_NAME" \
    --region "$REGION" \
    --runtime python3.13 \
    --role "$LAB_ROLE_ARN" \
    --handler worker_handler.lambda_handler \
    --code "S3Bucket=${ARTIFACT_BUCKET},S3Key=${WORKER_ZIP_KEY}" \
    --timeout 60 --memory-size 512 \
    --environment "Variables={TABLE_NAME=${TABLE_NAME}}" \
    --tags "Project=${PROJECT_TAG},Owner=${OWNER_TAG}" >/dev/null

  aws lambda wait function-active-v2 --function-name "$API_LAMBDA_NAME" --region "$REGION"
  aws lambda wait function-active-v2 --function-name "$WORKER_LAMBDA_NAME" --region "$REGION"

  API_LAMBDA_ARN="$(aws lambda get-function --function-name "$API_LAMBDA_NAME" --region "$REGION" --query Configuration.FunctionArn --output text)"
  WORKER_LAMBDA_ARN="$(aws lambda get-function --function-name "$WORKER_LAMBDA_NAME" --region "$REGION" --query Configuration.FunctionArn --output text)"

  aws lambda add-permission \
    --function-name "$WORKER_LAMBDA_NAME" --region "$REGION" \
    --statement-id "AllowS3InvokeWorker" --action "lambda:InvokeFunction" \
    --principal s3.amazonaws.com \
    --source-arn "arn:aws:s3:::${MEDIA_BUCKET}" --source-account "$ACCOUNT_ID" >/dev/null

  API_ID="$(aws apigatewayv2 create-api \
    --region "$REGION" --name "$API_NAME" --protocol-type HTTP \
    --cors-configuration "{\"AllowOrigins\":${ORIGINS_JSON},\"AllowMethods\":[\"GET\",\"POST\",\"OPTIONS\"],\"AllowHeaders\":[\"Content-Type\",\"X-Upload-Code\"],\"MaxAge\":300}" \
    --tags "Project=${PROJECT_TAG},Owner=${OWNER_TAG}" \
    --query ApiId --output text)"
  INTEGRATION_ID="$(aws apigatewayv2 create-integration \
    --region "$REGION" --api-id "$API_ID" --integration-type AWS_PROXY \
    --integration-uri "$API_LAMBDA_ARN" --payload-format-version 2.0 \
    --query IntegrationId --output text)"
  for ROUTE_KEY in "POST /uploads" "GET /images" "GET /images/{id}"; do
    aws apigatewayv2 create-route --region "$REGION" --api-id "$API_ID" \
      --route-key "$ROUTE_KEY" --target "integrations/${INTEGRATION_ID}" >/dev/null
  done

  if aws logs create-log-group --log-group-name "$API_ACCESS_LOG_GROUP" --region "$REGION" 2>/dev/null; then
    aws logs put-retention-policy --log-group-name "$API_ACCESS_LOG_GROUP" --retention-in-days 14 --region "$REGION" || true
    aws apigatewayv2 create-stage --region "$REGION" --api-id "$API_ID" \
      --stage-name '$default' --auto-deploy \
      --default-route-settings ThrottlingBurstLimit=20,ThrottlingRateLimit=10 \
      --access-log-settings "DestinationArn=arn:aws:logs:${REGION}:${ACCOUNT_ID}:log-group:${API_ACCESS_LOG_GROUP},Format={\"requestId\":\"\$context.requestId\",\"httpMethod\":\"\$context.httpMethod\",\"routeKey\":\"\$context.routeKey\",\"status\":\"\$context.status\"}" >/dev/null || \
    aws apigatewayv2 create-stage --region "$REGION" --api-id "$API_ID" \
      --stage-name '$default' --auto-deploy \
      --default-route-settings ThrottlingBurstLimit=20,ThrottlingRateLimit=10 >/dev/null
  else
    aws apigatewayv2 create-stage --region "$REGION" --api-id "$API_ID" \
      --stage-name '$default' --auto-deploy \
      --default-route-settings ThrottlingBurstLimit=20,ThrottlingRateLimit=10 >/dev/null
  fi

  aws lambda add-permission \
    --function-name "$API_LAMBDA_NAME" --region "$REGION" \
    --statement-id "AllowHttpApiInvoke" --action "lambda:InvokeFunction" \
    --principal apigateway.amazonaws.com \
    --source-arn "arn:aws:execute-api:${REGION}:${ACCOUNT_ID}:${API_ID}/*/*" >/dev/null

  create_cloudwatch_resources_cli
}

echo "=== [4/7] Xác thực và triển khai CloudFormation Stack ${STACK_NAME} ==="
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
    "UploadAccessCode=${UPLOAD_ACCESS_CODE}" \
    "AllowedOrigins=${ALLOWED_ORIGINS}" \
    "ArtifactBucket=${ARTIFACT_BUCKET}" \
    "ApiZipKey=${API_ZIP_KEY}" \
    "WorkerZipKey=${WORKER_ZIP_KEY}" \
    "ProjectTag=${PROJECT_TAG}" \
    "OwnerTag=${OWNER_TAG}" \
    "EnableApiAccessLogs=true"; then
  echo "Triển khai CloudFormation thành công (có API Access Logs)."
else
  echo "Cảnh báo: Deploy có EnableApiAccessLogs=true thất bại. Thử lại với EnableApiAccessLogs=false..."
  aws cloudformation delete-stack --stack-name "$STACK_NAME" --region "$REGION" >/dev/null 2>&1 || true
  aws cloudformation wait stack-delete-complete --stack-name "$STACK_NAME" --region "$REGION" >/dev/null 2>&1 || true
  if aws cloudformation deploy \
    --region "$REGION" \
    --stack-name "$STACK_NAME" \
    --template-file "$TEMPLATE_FILE" \
    --no-fail-on-empty-changeset \
    --parameter-overrides \
      "Suffix=${SUFFIX}" \
      "LabRoleArn=${LAB_ROLE_ARN}" \
      "UploadAccessCode=${UPLOAD_ACCESS_CODE}" \
      "AllowedOrigins=${ALLOWED_ORIGINS}" \
      "ArtifactBucket=${ARTIFACT_BUCKET}" \
      "ApiZipKey=${API_ZIP_KEY}" \
      "WorkerZipKey=${WORKER_ZIP_KEY}" \
      "ProjectTag=${PROJECT_TAG}" \
      "OwnerTag=${OWNER_TAG}" \
      "EnableApiAccessLogs=false"; then
    API_ACCESS_LOGS_ENABLED="false"
    echo "Triển khai CloudFormation thành công (tắt API Access Logs do giới hạn quyền lab)."
  else
    echo "Cảnh báo: CloudFormation không khả dụng trong phiên lab này. Chuyển sang fallback CLI..."
    aws cloudformation delete-stack --stack-name "$STACK_NAME" --region "$REGION" >/dev/null 2>&1 || true
    aws cloudformation wait stack-delete-complete --stack-name "$STACK_NAME" --region "$REGION" >/dev/null 2>&1 || true
    DEPLOY_MODE="cli"
    API_ACCESS_LOGS_ENABLED="best-effort"
    deploy_via_cli_fallback
  fi
fi

if [[ "$DEPLOY_MODE" == "cfn" ]]; then
  API_ID="$(aws cloudformation describe-stacks --stack-name "$STACK_NAME" --region "$REGION" \
    --query "Stacks[0].Outputs[?OutputKey=='ApiId'].OutputValue" --output text)"
  API_ENDPOINT="$(aws cloudformation describe-stacks --stack-name "$STACK_NAME" --region "$REGION" \
    --query "Stacks[0].Outputs[?OutputKey=='ApiEndpoint'].OutputValue" --output text)"
  WORKER_LAMBDA_ARN="$(aws lambda get-function --function-name "$WORKER_LAMBDA_NAME" --region "$REGION" \
    --query Configuration.FunctionArn --output text)"
else
  API_ENDPOINT="https://${API_ID}.execute-api.${REGION}.amazonaws.com"
fi

echo "=== [5/7] Gắn S3 Event Notification (prefix originals/) cho Lambda Worker ==="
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

echo "=== [6/7] Đồng bộ giao diện Frontend lên S3 ==="
aws s3 sync "${ROOT_DIR}/frontend" "s3://${FRONTEND_BUCKET}/" --delete --region "$REGION" >/dev/null

echo "=== [7/7] Lưu trạng thái phiên triển khai (chmod 600, không in mã demo) ==="
cat > "$STATE_FILE" <<EOF
DEPLOY_MODE=${DEPLOY_MODE}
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
echo "=== TRIỂN KHAI TUẦN 3 THÀNH CÔNG (${DEPLOY_MODE}) ==="
echo "Stack Name     : ${STACK_NAME}"
echo "API Endpoint   : ${API_ENDPOINT}"
echo "Frontend HTTPS : ${FRONTEND_HTTPS_URL}"
echo "Frontend HTTP  : ${FRONTEND_WEBSITE_URL}"
echo "DynamoDB       : ${TABLE_NAME}"
echo "Media Bucket   : ${MEDIA_BUCKET}"
echo "Dashboard      : ${DASHBOARD_NAME}"
echo "Access Logs    : ${API_ACCESS_LOGS_ENABLED}"
echo "Đã lưu cấu hình phiên vào: ${STATE_FILE} (đã ẩn UPLOAD_ACCESS_CODE)."

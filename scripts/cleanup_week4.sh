#!/usr/bin/env bash
# Script dọn sạch 100% tài nguyên Tuần 4 (S3 versions, CloudFormation stack, SSM Parameter, Alarms, Dashboard, Logs)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE_FILE="${SCRIPT_DIR}/deploy_state.env"

if [[ ! -f "$STATE_FILE" ]]; then
  echo "Không tìm thấy ${STATE_FILE}. Không có thông tin phiên triển khai để dọn."
  exit 1
fi

# shellcheck disable=SC1090
source "$STATE_FILE"

empty_and_delete_bucket() {
  local bucket="$1"
  if [[ -z "$bucket" ]]; then
    return 0
  fi
  if ! aws s3api head-bucket --bucket "$bucket" --region "$REGION" 2>/dev/null; then
    echo "Bucket ${bucket} không tồn tại hoặc đã xóa."
    return 0
  fi

  echo "Đang xóa toàn bộ object versions và delete markers trong ${bucket}..."
  python3 - "$bucket" "$REGION" <<'PY'
import json, subprocess, sys
bucket, region = sys.argv[1], sys.argv[2]
while True:
    raw = subprocess.check_output(
        ["aws", "s3api", "list-object-versions", "--bucket", bucket, "--region", region, "--output", "json"],
        text=True,
    )
    data = json.loads(raw or "{}")
    objs = [{"Key": i["Key"], "VersionId": i["VersionId"]} for i in data.get("Versions", [])]
    objs += [{"Key": i["Key"], "VersionId": i["VersionId"]} for i in data.get("DeleteMarkers", [])]
    if not objs:
        break
    for i in range(0, len(objs), 1000):
        batch = json.dumps({"Objects": objs[i:i + 1000], "Quiet": True})
        subprocess.check_call(
            ["aws", "s3api", "delete-objects", "--bucket", bucket, "--region", region, "--delete", batch],
            stdout=subprocess.DEVNULL,
        )
PY
  aws s3api delete-bucket --bucket "$bucket" --region "$REGION"
  echo "Đã xóa bucket ${bucket}."
}

echo "=== [1/5] Dọn sạch các object versions trong 3 S3 bucket trước khi xóa stack ==="
empty_and_delete_bucket "${MEDIA_BUCKET:-}"
empty_and_delete_bucket "${FRONTEND_BUCKET:-}"
empty_and_delete_bucket "${ARTIFACT_BUCKET:-}"

echo "=== [2/5] Xóa CloudFormation stack và SSM Parameter Store ==="
if [[ -n "${STACK_NAME:-}" ]]; then
  aws cloudformation delete-stack --stack-name "$STACK_NAME" --region "$REGION" 2>/dev/null || true
  aws cloudformation wait stack-delete-complete --stack-name "$STACK_NAME" --region "$REGION" 2>/dev/null || true
  echo "Đã hoàn tất xóa stack ${STACK_NAME}."
fi
if [[ -n "${UPLOAD_CODE_PARAM_NAME:-}" ]]; then
  aws ssm delete-parameter --name "$UPLOAD_CODE_PARAM_NAME" --region "$REGION" 2>/dev/null || true
  echo "Đã xóa SSM Parameter: ${UPLOAD_CODE_PARAM_NAME}."
fi

echo "=== [3/5] Xóa vét phòng hờ tài nguyên API Gateway, Lambda, DynamoDB, CloudWatch ==="
if [[ -n "${API_ID:-}" ]]; then
  aws apigatewayv2 delete-api --api-id "$API_ID" --region "$REGION" 2>/dev/null || true
fi
for fn in "${API_LAMBDA_NAME:-}" "${WORKER_LAMBDA_NAME:-}"; do
  if [[ -n "$fn" ]]; then
    aws lambda delete-function --function-name "$fn" --region "$REGION" 2>/dev/null || true
    aws logs delete-log-group --log-group-name "/aws/lambda/${fn}" --region "$REGION" 2>/dev/null || true
  fi
done
if [[ -n "${API_ACCESS_LOG_GROUP:-}" ]]; then
  aws logs delete-log-group --log-group-name "$API_ACCESS_LOG_GROUP" --region "$REGION" 2>/dev/null || true
fi
if [[ -n "${TABLE_NAME:-}" ]]; then
  aws dynamodb delete-table --table-name "$TABLE_NAME" --region "$REGION" 2>/dev/null || true
fi
if [[ -n "${SUFFIX:-}" ]]; then
  aws cloudwatch delete-alarms --region "$REGION" --alarm-names \
    "isc-alarm-api-errors-${SUFFIX}" \
    "isc-alarm-api-throttles-${SUFFIX}" \
    "isc-alarm-worker-errors-${SUFFIX}" \
    "isc-alarm-worker-throttles-${SUFFIX}" 2>/dev/null || true
fi
if [[ -n "${DASHBOARD_NAME:-}" ]]; then
  aws cloudwatch delete-dashboards --region "$REGION" --dashboard-names "$DASHBOARD_NAME" 2>/dev/null || true
fi

echo "=== [4/5] Xác nhận toàn bộ tài nguyên isc-* còn lại về 0 ==="
NOW_VN="$(TZ=Asia/Ho_Chi_Minh date '+%Y-%m-%d %H:%M:%S UTC+07')"
echo "Thời gian kiểm tra    : ${NOW_VN}"
echo "CloudFormation stacks : $(aws cloudformation list-stacks --region "$REGION" --stack-status-filter CREATE_COMPLETE UPDATE_COMPLETE ROLLBACK_COMPLETE CREATE_IN_PROGRESS DELETE_IN_PROGRESS --query "StackSummaries[?starts_with(StackName,'isc-')].StackName" --output text || true)"
echo "API Gateway APIs      : $(aws apigatewayv2 get-apis --region "$REGION" --query "Items[?starts_with(Name,'isc-')].Name" --output text || true)"
echo "Lambda functions      : $(aws lambda list-functions --region "$REGION" --query "Functions[?starts_with(FunctionName,'isc-')].FunctionName" --output text || true)"
echo "DynamoDB tables       : $(aws dynamodb list-tables --region "$REGION" --query "TableNames[?starts_with(@,'isc-')]" --output text || true)"
echo "S3 buckets            : $(aws s3api list-buckets --query "Buckets[?starts_with(Name,'isc-')].Name" --output text || true)"
echo "CloudWatch Alarms     : $(aws cloudwatch describe-alarms --region "$REGION" --alarm-name-prefix 'isc-alarm-' --query "MetricAlarms[].AlarmName" --output text || true)"
echo "CloudWatch Dashboards : $(aws cloudwatch list-dashboards --region "$REGION" --dashboard-name-prefix 'isc-dashboard-' --query "DashboardEntries[].DashboardName" --output text || true)"
echo "SSM Parameters (/isc) : $(aws ssm get-parameters-by-path --path '/isc' --recursive --region "$REGION" --query "Parameters[].Name" --output text 2>/dev/null || true)"

echo "=== [5/5] Xóa file tạm cục bộ và deploy_state.env ==="
rm -f "${SCRIPT_DIR}/football.jpg" "${SCRIPT_DIR}/fake_image.jpg" "${SCRIPT_DIR}/oversize.bin" "$STATE_FILE"
echo "=== HOÀN TẤT DỌN DẸP 100% TÀI NGUYÊN TUẦN 4 ==="

#!/usr/bin/env bash
# Script dọn sạch toàn bộ tài nguyên Tuần 2 trên AWS Learner Lab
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
    objs = []
    for item in data.get("Versions", []):
        objs.append({"Key": item["Key"], "VersionId": item["VersionId"]})
    for item in data.get("DeleteMarkers", []):
        objs.append({"Key": item["Key"], "VersionId": item["VersionId"]})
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

echo "=== [1/5] Xóa API Gateway HTTP API ==="
aws apigatewayv2 delete-api --api-id "$API_ID" --region "$REGION" 2>/dev/null || true

echo "=== [2/5] Xóa 2 hàm Lambda và CloudWatch Log Groups ==="
for fn in "$API_LAMBDA_NAME" "$WORKER_LAMBDA_NAME"; do
  aws lambda delete-function --function-name "$fn" --region "$REGION" 2>/dev/null || true
  aws logs delete-log-group --log-group-name "/aws/lambda/${fn}" --region "$REGION" 2>/dev/null || true
done

echo "=== [3/5] Xóa bảng DynamoDB ==="
aws dynamodb delete-table --table-name "$TABLE_NAME" --region "$REGION" 2>/dev/null || true

echo "=== [4/5] Xóa sạch 2 S3 bucket (bao gồm versions và delete markers) ==="
empty_and_delete_bucket "$MEDIA_BUCKET"
empty_and_delete_bucket "$FRONTEND_BUCKET"

echo "=== [5/5] Xác nhận tài nguyên sau dọn dẹp ==="
NOW_VN="$(TZ=Asia/Ho_Chi_Minh date '+%Y-%m-%d %H:%M:%S UTC+07')"
echo "Thời gian kiểm tra: ${NOW_VN}"
echo "Lambda còn lại (lọc isc-):"
aws lambda list-functions --region "$REGION" --query "Functions[?starts_with(FunctionName,'isc-')].FunctionName" --output text || true
echo "DynamoDB còn lại (lọc isc-):"
aws dynamodb list-tables --region "$REGION" --query "TableNames[?starts_with(@,'isc-')]" --output text || true
echo "S3 bucket còn lại (lọc isc-):"
aws s3api list-buckets --query "Buckets[?starts_with(Name,'isc-')].Name" --output text || true

rm -f "${SCRIPT_DIR}/football.jpg" "${SCRIPT_DIR}/fake_image.jpg" "${SCRIPT_DIR}/oversize.bin" "$STATE_FILE"
echo "=== HOÀN TẤT DỌN DẸP TÀI NGUYÊN TUẦN 2 ==="

#!/usr/bin/env bash
# Script kiểm thử tích hợp, bảo mật, chống trùng sự kiện và CloudWatch Tuần 3
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE_FILE="${SCRIPT_DIR}/deploy_state.env"

if [[ ! -f "$STATE_FILE" ]]; then
  echo "Không tìm thấy ${STATE_FILE}. Hãy chạy scripts/deploy_week3.sh trước."
  exit 1
fi

# shellcheck disable=SC1090
source "$STATE_FILE"

ALLOWED_ORIGIN_PRIMARY="${ALLOWED_ORIGINS%%,*}"
SAMPLE_JPG="${SCRIPT_DIR}/football.jpg"
if [[ ! -f "$SAMPLE_JPG" ]]; then
  echo "=== Tải ảnh mẫu football.jpg (CC BY-SA 3.0) từ Wikimedia Commons ==="
  curl -sSL -A "ImageSharingCapstoneTest/1.0" \
    "https://upload.wikimedia.org/wikipedia/commons/1/1d/Football_Pallo_valmiina-cropped.jpg" \
    -o "$SAMPLE_JPG"
fi

echo "=== [Case 1] Kiểm tra Strict CORS (origin hợp lệ vs origin lạ) ==="
ALLOW_HEADERS_FILE="$(mktemp)"
ALLOW_CODE="$(curl -s -D "$ALLOW_HEADERS_FILE" -o /dev/null -w '%{http_code}' -X OPTIONS "${API_ENDPOINT}/uploads" \
  -H "Origin: ${ALLOWED_ORIGIN_PRIMARY}" \
  -H "Access-Control-Request-Method: POST")"
echo "Allowed Origin OPTIONS HTTP: ${ALLOW_CODE}"
grep -i "access-control-allow-origin" "$ALLOW_HEADERS_FILE" || true
[[ "$ALLOW_CODE" == "204" ]]
grep -iq "access-control-allow-origin: ${ALLOWED_ORIGIN_PRIMARY}" "$ALLOW_HEADERS_FILE"

EVIL_HEADERS_FILE="$(mktemp)"
EVIL_CODE="$(curl -s -D "$EVIL_HEADERS_FILE" -o /dev/null -w '%{http_code}' -X GET "${API_ENDPOINT}/images" \
  -H "Origin: https://evil.example")"
echo "Evil Origin GET HTTP: ${EVIL_CODE}"
[[ "$EVIL_CODE" == "403" ]]
if grep -iq "access-control-allow-origin" "$EVIL_HEADERS_FILE"; then
  echo "LỖI: Phản hồi cho origin lạ không được chứa Access-Control-Allow-Origin!"
  exit 1
fi
rm -f "$ALLOW_HEADERS_FILE" "$EVIL_HEADERS_FILE"
echo "Strict CORS: PASS"

echo "=== [Case 2] Xác thực & kiểm tra đầu vào (401 / 400 / 404) ==="
CODE_401="$(curl -s -o /dev/null -w '%{http_code}' -X POST "${API_ENDPOINT}/uploads" \
  -H "Content-Type: application/json" -H "X-Upload-Code: invalid-code" \
  -d '{"contentType":"image/jpeg"}')"
CODE_400="$(curl -s -o /dev/null -w '%{http_code}' -X POST "${API_ENDPOINT}/uploads" \
  -H "Content-Type: application/json" -H "X-Upload-Code: ${UPLOAD_ACCESS_CODE}" \
  -d '{"contentType":"application/pdf"}')"
CODE_404="$(curl -s -o /dev/null -w '%{http_code}' "${API_ENDPOINT}/images/nonexistent-id-000")"
echo "401=${CODE_401}, 400=${CODE_400}, 404=${CODE_404}"
[[ "$CODE_401" == "401" && "$CODE_400" == "400" && "$CODE_404" == "404" ]]

echo "=== [Case 3] Luồng upload ảnh hợp lệ -> S3 -> Worker -> APPROVED ==="
INIT_JSON="$(curl -sS -X POST "${API_ENDPOINT}/uploads" \
  -H "Content-Type: application/json" \
  -H "X-Upload-Code: ${UPLOAD_ACCESS_CODE}" \
  -d '{"contentType":"image/jpeg"}')"
IMAGE_ID="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["imageId"])' <<< "$INIT_JSON")"
echo "imageId: ${IMAGE_ID}"

S3_STATUS="$(python3 - "$INIT_JSON" "$SAMPLE_JPG" <<'PY'
import json, subprocess, sys
data = json.loads(sys.argv[1])
cmd = ["curl", "-s", "-o", "/dev/null", "-w", "%{http_code}"]
for k, v in data["upload"]["fields"].items():
    cmd.extend(["-F", f"{k}={v}"])
cmd.extend(["-F", f"file=@{sys.argv[2]};type=image/jpeg", data["upload"]["url"]])
print(subprocess.check_output(cmd, text=True).strip())
PY
)"
echo "S3 Presigned POST HTTP: ${S3_STATUS}"
[[ "$S3_STATUS" == "204" || "$S3_STATUS" == "201" ]]

STATUS="PENDING"
DETAIL_JSON=""
for i in $(seq 1 20); do
  sleep 2
  DETAIL_JSON="$(curl -sS "${API_ENDPOINT}/images/${IMAGE_ID}")"
  STATUS="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["status"])' <<< "$DETAIL_JSON")"
  echo "Poll ${i}: status=${STATUS}"
  if [[ "$STATUS" == "APPROVED" || "$STATUS" == "REJECTED" || "$STATUS" == "ERROR" ]]; then
    break
  fi
done
[[ "$STATUS" == "APPROVED" ]]

python3 - "$DETAIL_JSON" <<'PY'
import json, sys, urllib.request
d = json.loads(sys.argv[1])
print("Tags:", d.get("tags"), "| VersionId:", d.get("versionId"))
assert "versionId=" in d["originalUrl"], "Missing versionId in originalUrl"
with urllib.request.urlopen(d["thumbnailUrl"]) as r:
    thumb_bytes = r.read()
    print("Thumbnail HTTP:", r.status, "| Bytes:", len(thumb_bytes))
    assert r.status == 200 and len(thumb_bytes) > 0
with urllib.request.urlopen(d["originalUrl"]) as r:
    orig_bytes = r.read()
    print("Original (Versioned) HTTP:", r.status, "| Bytes:", len(orig_bytes))
    assert r.status == 200 and len(orig_bytes) > 0
PY

echo "=== [Case 4] Truy cập thẳng S3 không ký (originals & thumbs) -> kỳ vọng 403 ==="
ORIG_403="$(curl -s -o /dev/null -w '%{http_code}' "https://${MEDIA_BUCKET}.s3.${REGION}.amazonaws.com/originals/${IMAGE_ID}")"
THUMB_403="$(curl -s -o /dev/null -w '%{http_code}' "https://${MEDIA_BUCKET}.s3.${REGION}.amazonaws.com/thumbs/${IMAGE_ID}.jpg")"
echo "Direct S3 originals=${ORIG_403}, thumbs=${THUMB_403}"
[[ "$ORIG_403" == "403" && "$THUMB_403" == "403" ]]

echo "=== [Case 5] Gallery và tìm kiếm theo tag (hoa / thường / không tồn tại) ==="
FIRST_TAG="$(python3 -c 'import json,sys; tags=json.load(sys.stdin).get("tags",[]); print(tags[0] if tags else "ball")' <<< "$DETAIL_JSON")"
UPPER_TAG="$(echo "$FIRST_TAG" | tr '[:lower:]' '[:upper:]')"
ENCODED_LOWER="$(python3 -c 'import urllib.parse,sys; print(urllib.parse.quote(sys.argv[1]))' "$FIRST_TAG")"
ENCODED_UPPER="$(python3 -c 'import urllib.parse,sys; print(urllib.parse.quote(sys.argv[1]))' "$UPPER_TAG")"
curl -sS "${API_ENDPOINT}/images" | python3 -c 'import json,sys; d=json.load(sys.stdin); print("Gallery count:", d["count"]); assert d["count"] >= 1'
curl -sS "${API_ENDPOINT}/images?tag=${ENCODED_LOWER}" | python3 -c 'import json,sys; d=json.load(sys.stdin); print("Search lower count:", d["count"]); assert d["count"] >= 1'
curl -sS "${API_ENDPOINT}/images?tag=${ENCODED_UPPER}" | python3 -c 'import json,sys; d=json.load(sys.stdin); print("Search upper count:", d["count"]); assert d["count"] >= 1'
curl -sS "${API_ENDPOINT}/images?tag=khong-ton-tai-xyz" | python3 -c 'import json,sys; d=json.load(sys.stdin); print("Search empty count:", d["count"]); assert d["count"] == 0'

echo "=== [Case 6] Chống trùng sự kiện S3 (Idempotency) ==="
OBJ_VERSION_ID="$(aws s3api head-object --bucket "$MEDIA_BUCKET" --key "originals/${IMAGE_ID}" --region "$REGION" --query VersionId --output text)"
DUP_PAYLOAD="$(mktemp)"
DUP_OUT="$(mktemp)"
cat > "$DUP_PAYLOAD" <<JSON
{"Records":[{"s3":{"bucket":{"name":"${MEDIA_BUCKET}"},"object":{"key":"originals/${IMAGE_ID}","versionId":"${OBJ_VERSION_ID}"}}}]}
JSON
aws lambda invoke --region "$REGION" --function-name "$WORKER_LAMBDA_NAME" \
  --cli-binary-format raw-in-base64-out \
  --payload "file://${DUP_PAYLOAD}" "$DUP_OUT" >/dev/null
cat "$DUP_OUT"
echo ""
python3 - "$DUP_OUT" <<'PY'
import json, sys
res = json.load(open(sys.argv[1], encoding="utf-8"))
assert res["results"][0]["status"] == "SKIPPED", f"Expected SKIPPED, got {res}"
PY
FEED_MATCH_COUNT="$(aws dynamodb query --region "$REGION" --table-name "$TABLE_NAME" \
  --key-condition-expression "PK = :pk" \
  --expression-attribute-values '{":pk":{"S":"FEED#APPROVED"}}' \
  --query "length(Items[?imageId.S=='${IMAGE_ID}'])" --output text)"
echo "FEED#APPROVED count for ${IMAGE_ID}: ${FEED_MATCH_COUNT}"
[[ "$FEED_MATCH_COUNT" == "1" ]]
rm -f "$DUP_PAYLOAD" "$DUP_OUT"

echo "=== [Case 7] File giả ảnh (.jpg nội dung text) -> ERROR, vắng khỏi Gallery ==="
FAKE_INIT="$(curl -sS -X POST "${API_ENDPOINT}/uploads" \
  -H "Content-Type: application/json" -H "X-Upload-Code: ${UPLOAD_ACCESS_CODE}" \
  -d '{"contentType":"image/jpeg"}')"
FAKE_ID="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["imageId"])' <<< "$FAKE_INIT")"
FAKE_FILE="${SCRIPT_DIR}/fake_image.jpg"
echo "not-a-real-jpeg" > "$FAKE_FILE"
python3 - "$FAKE_INIT" "$FAKE_FILE" <<'PY' >/dev/null
import json, subprocess, sys
data = json.loads(sys.argv[1])
cmd = ["curl", "-s", "-o", "/dev/null"]
for k, v in data["upload"]["fields"].items():
    cmd.extend(["-F", f"{k}={v}"])
cmd.extend(["-F", f"file=@{sys.argv[2]};type=image/jpeg", data["upload"]["url"]])
subprocess.check_call(cmd)
PY
FAKE_STATUS="PENDING"
for i in $(seq 1 15); do
  sleep 2
  FAKE_DETAIL="$(curl -sS "${API_ENDPOINT}/images/${FAKE_ID}")"
  FAKE_STATUS="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["status"])' <<< "$FAKE_DETAIL")"
  if [[ "$FAKE_STATUS" == "ERROR" || "$FAKE_STATUS" == "APPROVED" ]]; then
    echo "Fake image status: ${FAKE_STATUS}"
    python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert "thumbnailUrl" not in d and "originalUrl" not in d; print("errorReason:", d.get("errorReason"))' "$FAKE_DETAIL"
    break
  fi
done
[[ "$FAKE_STATUS" == "ERROR" ]]

echo "=== [Case 8] File vượt quá 5 MiB -> S3 Presigned POST từ chối (HTTP 400) ==="
BIG_FILE="${SCRIPT_DIR}/oversize.bin"
dd if=/dev/zero of="$BIG_FILE" bs=1048576 count=6 status=none
BIG_INIT="$(curl -sS -X POST "${API_ENDPOINT}/uploads" \
  -H "Content-Type: application/json" -H "X-Upload-Code: ${UPLOAD_ACCESS_CODE}" \
  -d '{"contentType":"image/jpeg"}')"
BIG_CODE="$(python3 - "$BIG_INIT" "$BIG_FILE" <<'PY'
import json, subprocess, sys
data = json.loads(sys.argv[1])
cmd = ["curl", "-s", "-o", "/dev/null", "-w", "%{http_code}"]
for k, v in data["upload"]["fields"].items():
    cmd.extend(["-F", f"{k}={v}"])
cmd.extend(["-F", f"file=@{sys.argv[2]};type=image/jpeg", data["upload"]["url"]])
print(subprocess.check_output(cmd, text=True).strip())
PY
)"
echo "Oversize S3 POST HTTP: ${BIG_CODE}"
[[ "$BIG_CODE" == "400" ]]

echo "=== [Case 9] Presigned POST hết hạn -> S3 từ chối (HTTP 403) ==="
EXPIRED_CODE="$(python3 - "$MEDIA_BUCKET" "$REGION" "$SAMPLE_JPG" <<'PY'
import boto3, subprocess, sys, time
bucket, region, jpg_path = sys.argv[1], sys.argv[2], sys.argv[3]
s3 = boto3.client("s3", region_name=region)
post = s3.generate_presigned_post(
    Bucket=bucket,
    Key="originals/expired-test-object",
    Fields={"Content-Type": "image/jpeg"},
    Conditions=[{"Content-Type": "image/jpeg"}, ["content-length-range", 1, 5 * 1024 * 1024]],
    ExpiresIn=2,
)
time.sleep(4)
cmd = ["curl", "-s", "-o", "/dev/null", "-w", "%{http_code}"]
for k, v in post["fields"].items():
    cmd.extend(["-F", f"{k}={v}"])
cmd.extend(["-F", f"file=@{jpg_path};type=image/jpeg", post["url"]])
print(subprocess.check_output(cmd, text=True).strip())
PY
)"
echo "Expired Presigned POST HTTP: ${EXPIRED_CODE}"
[[ "$EXPIRED_CODE" == "403" ]]

echo "=== [Case 10] Kiểm chứng CloudWatch Alarms, Dashboard & Structured Logs ==="
ALARM_COUNT="$(aws cloudwatch describe-alarms --region "$REGION" \
  --alarm-name-prefix "isc-alarm-" \
  --query "length(MetricAlarms[?ends_with(AlarmName,'-${SUFFIX}')])" --output text)"
echo "CloudWatch Alarms count (expected 4): ${ALARM_COUNT}"
[[ "$ALARM_COUNT" == "4" ]]
aws cloudwatch describe-alarms --region "$REGION" \
  --alarm-name-prefix "isc-alarm-" \
  --query "MetricAlarms[?ends_with(AlarmName,'-${SUFFIX}')].{Name:AlarmName,State:StateValue,Metric:MetricName,Threshold:Threshold}" \
  --output table

aws cloudwatch get-dashboard --region "$REGION" --dashboard-name "$DASHBOARD_NAME" \
  --query "DashboardName" --output text

echo "Log mẫu Lambda API có imageId:"
aws logs filter-log-events --region "$REGION" \
  --log-group-name "/aws/lambda/${API_LAMBDA_NAME}" \
  --filter-pattern "$IMAGE_ID" \
  --query "events[0].message" --output text || true

echo "Log mẫu Lambda Worker có imageId:"
aws logs filter-log-events --region "$REGION" \
  --log-group-name "/aws/lambda/${WORKER_LAMBDA_NAME}" \
  --filter-pattern "$IMAGE_ID" \
  --query "events[0].message" --output text || true

echo "=== TẤT CẢ 10 NHÓM CA KIỂM THỬ TUẦN 3 ĐỀU ĐẠT ==="

#!/usr/bin/env bash
# Script kiểm thử thành phần và luồng upload đầy đủ trên AWS Learner Lab
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE_FILE="${SCRIPT_DIR}/deploy_state.env"

if [[ ! -f "$STATE_FILE" ]]; then
  echo "Không tìm thấy ${STATE_FILE}. Hãy chạy scripts/deploy_week2.sh trước."
  exit 1
fi

# shellcheck disable=SC1090
source "$STATE_FILE"

SAMPLE_JPG="${SCRIPT_DIR}/football.jpg"
if [[ ! -f "$SAMPLE_JPG" ]]; then
  echo "=== Tải ảnh mẫu football.jpg (CC BY-SA 3.0) từ Wikimedia Commons ==="
  curl -sSL -A "ImageSharingCapstoneTest/1.0" \
    "https://upload.wikimedia.org/wikipedia/commons/1/1d/Football_Pallo_valmiina-cropped.jpg" \
    -o "$SAMPLE_JPG"
fi

echo "=== [Case 1] Sai mã upload demo -> kỳ vọng HTTP 401 ==="
CODE_401="$(curl -s -o /dev/null -w '%{http_code}' -X POST "${API_ENDPOINT}/uploads" \
  -H "Content-Type: application/json" \
  -H "X-Upload-Code: invalid-code" \
  -d '{"contentType":"image/jpeg"}')"
echo "HTTP Status: ${CODE_401}"
[[ "$CODE_401" == "401" ]]

echo "=== [Case 2] Sai contentType -> kỳ vọng HTTP 400 ==="
CODE_400="$(curl -s -o /dev/null -w '%{http_code}' -X POST "${API_ENDPOINT}/uploads" \
  -H "Content-Type: application/json" \
  -H "X-Upload-Code: ${UPLOAD_ACCESS_CODE}" \
  -d '{"contentType":"application/pdf"}')"
echo "HTTP Status: ${CODE_400}"
[[ "$CODE_400" == "400" ]]

echo "=== [Case 3] ID không tồn tại -> kỳ vọng HTTP 404 ==="
CODE_404="$(curl -s -o /dev/null -w '%{http_code}' "${API_ENDPOINT}/images/nonexistent-id-000")"
echo "HTTP Status: ${CODE_404}"
[[ "$CODE_404" == "404" ]]

echo "=== [Case 4] Luồng upload ảnh hợp lệ -> S3 -> Worker -> APPROVED ==="
INIT_JSON="$(curl -sS -X POST "${API_ENDPOINT}/uploads" \
  -H "Content-Type: application/json" \
  -H "X-Upload-Code: ${UPLOAD_ACCESS_CODE}" \
  -d '{"contentType":"image/jpeg"}')"

IMAGE_ID="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["imageId"])' <<< "$INIT_JSON")"
echo "Đã cấp imageId: ${IMAGE_ID}"

S3_STATUS="$(python3 - "$INIT_JSON" "$SAMPLE_JPG" <<'PY'
import json, sys, subprocess

data = json.loads(sys.argv[1])
jpg_path = sys.argv[2]
url = data["upload"]["url"]
fields = data["upload"]["fields"]

cmd = ["curl", "-s", "-o", "/dev/null", "-w", "%{http_code}"]
for k, v in fields.items():
    cmd.extend(["-F", f"{k}={v}"])
cmd.extend(["-F", f"file=@{jpg_path};type=image/jpeg", url])
print(subprocess.check_output(cmd, text=True).strip())
PY
)"
echo "S3 Presigned POST HTTP Status: ${S3_STATUS}"
[[ "$S3_STATUS" == "204" || "$S3_STATUS" == "201" ]]

STATUS="PENDING"
DETAIL_JSON=""
for i in $(seq 1 20); do
  sleep 2
  DETAIL_JSON="$(curl -sS "${API_ENDPOINT}/images/${IMAGE_ID}")"
  STATUS="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["status"])' <<< "$DETAIL_JSON")"
  echo "Lần kiểm tra ${i}: status=${STATUS}"
  if [[ "$STATUS" == "APPROVED" || "$STATUS" == "REJECTED" || "$STATUS" == "ERROR" ]]; then
    break
  fi
done
[[ "$STATUS" == "APPROVED" ]]

THUMB_HTTP="$(python3 - "$DETAIL_JSON" <<'PY'
import json, sys, urllib.request
d = json.loads(sys.argv[1])
print("Tags:", d.get("tags"))
req = urllib.request.Request(d["thumbnailUrl"], method="GET")
with urllib.request.urlopen(req) as r:
    print("Thumbnail HTTP:", r.status, "Bytes:", len(r.read()))
PY
)"
echo "$THUMB_HTTP"

echo "=== [Case 5] Truy cập thẳng S3 không ký -> kỳ vọng HTTP 403 ==="
DIRECT_403="$(curl -s -o /dev/null -w '%{http_code}' "https://${MEDIA_BUCKET}.s3.${REGION}.amazonaws.com/originals/${IMAGE_ID}")"
echo "Direct S3 HTTP Status: ${DIRECT_403}"
[[ "$DIRECT_403" == "403" ]]

echo "=== [Case 6] Kiểm tra Gallery và Search theo tag (ball / BALL / không tồn tại) ==="
FIRST_TAG="$(python3 -c 'import json,sys; tags=json.load(sys.stdin).get("tags",[]); print(tags[0] if tags else "ball")' <<< "$DETAIL_JSON")"
UPPER_TAG="$(echo "$FIRST_TAG" | tr '[:lower:]' '[:upper:]')"

curl -sS "${API_ENDPOINT}/images" | python3 -c 'import json,sys; d=json.load(sys.stdin); print("Gallery count:", d["count"])'
curl -sS "${API_ENDPOINT}/images?tag=${FIRST_TAG}" | python3 -c 'import json,sys; d=json.load(sys.stdin); print("Search lower count:", d["count"])'
curl -sS "${API_ENDPOINT}/images?tag=${UPPER_TAG}" | python3 -c 'import json,sys; d=json.load(sys.stdin); print("Search upper count:", d["count"])'
curl -sS "${API_ENDPOINT}/images?tag=khong-ton-tai-xyz" | python3 -c 'import json,sys; d=json.load(sys.stdin); print("Search empty count:", d["count"])'

echo "=== [Case 7] File giả ảnh (.jpg nhưng nội dung text) -> kỳ vọng ERROR ==="
FAKE_INIT="$(curl -sS -X POST "${API_ENDPOINT}/uploads" \
  -H "Content-Type: application/json" \
  -H "X-Upload-Code: ${UPLOAD_ACCESS_CODE}" \
  -d '{"contentType":"image/jpeg"}')"
FAKE_ID="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["imageId"])' <<< "$FAKE_INIT")"
FAKE_FILE="${SCRIPT_DIR}/fake_image.jpg"
echo "not-a-real-jpeg" > "$FAKE_FILE"

python3 - "$FAKE_INIT" "$FAKE_FILE" <<'PY' >/dev/null
import json, sys, subprocess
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
    echo "Fake image result: ${FAKE_DETAIL}"
    break
  fi
done
[[ "$FAKE_STATUS" == "ERROR" ]]

echo "=== [Case 8] File vượt quá 5 MiB -> kỳ vọng S3 Presigned POST từ chối (HTTP 400) ==="
BIG_FILE="${SCRIPT_DIR}/oversize.bin"
dd if=/dev/zero of="$BIG_FILE" bs=1048576 count=6 status=none
BIG_INIT="$(curl -sS -X POST "${API_ENDPOINT}/uploads" \
  -H "Content-Type: application/json" \
  -H "X-Upload-Code: ${UPLOAD_ACCESS_CODE}" \
  -d '{"contentType":"image/jpeg"}')"
BIG_CODE="$(python3 - "$BIG_INIT" "$BIG_FILE" <<'PY'
import json, sys, subprocess
data = json.loads(sys.argv[1])
cmd = ["curl", "-s", "-o", "/dev/null", "-w", "%{http_code}"]
for k, v in data["upload"]["fields"].items():
    cmd.extend(["-F", f"{k}={v}"])
cmd.extend(["-F", f"file=@{sys.argv[2]};type=image/jpeg", data["upload"]["url"]])
print(subprocess.check_output(cmd, text=True).strip())
PY
)"
echo "Oversize S3 POST HTTP Status: ${BIG_CODE}"
[[ "$BIG_CODE" == "400" ]]

echo "=== [Case 9] Truy vấn trực tiếp DynamoDB Query cho FEED#APPROVED ==="
aws dynamodb query \
  --region "$REGION" \
  --table-name "$TABLE_NAME" \
  --key-condition-expression "PK = :pk" \
  --expression-attribute-values '{":pk":{"S":"FEED#APPROVED"}}' \
  --query "Items[*].{SK:SK.S,imageId:imageId.S,tags:tags.L[*].S}" \
  --output json

echo "=== TẤT CẢ CA KIỂM THỬ TUẦN 2 ĐỀU ĐẠT ==="

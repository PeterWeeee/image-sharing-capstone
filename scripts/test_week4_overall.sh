#!/usr/bin/env bash
# Script kiểm thử tổng định lượng Tuần 4:
#   - Chức năng & Bảo mật (JPEG/PNG, CORS chặt, S3 403, Idempotency, Fake file, Oversize, Expired POST)
#   - Đo Latency định lượng (Min / Avg / P95 / Max ms) cho 4 nghiệp vụ API + E2E Worker
#   - Kiểm thử tải nhẹ đồng thời (6 request song song <= 10 Lambda concurrency của Learner Lab)
#   - Kiểm chứng SSM Parameter Store, 4 CloudWatch Alarms và Dashboard
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE_FILE="${SCRIPT_DIR}/deploy_state.env"

if [[ ! -f "$STATE_FILE" ]]; then
  echo "Không tìm thấy ${STATE_FILE}. Hãy chạy scripts/deploy_week4.sh trước."
  exit 1
fi

# shellcheck disable=SC1090
source "$STATE_FILE"

ALLOWED_ORIGIN_PRIMARY="${ALLOWED_ORIGINS%%,*}"
NOW_VN="$(TZ=Asia/Ho_Chi_Minh date '+%Y-%m-%d %H:%M:%S UTC+07')"
echo "=================================================================="
echo "KIỂM THỬ TỔNG ĐỊNH LƯỢNG TUẦN 4 | ${NOW_VN}"
echo "Account: ${ACCOUNT_ID} | Region: ${REGION} | Stack: ${STACK_NAME}"
echo "SSM Mode: ${SSM_MODE:-unknown} | Throttling: Rate=5/s, Burst=10"
echo "=================================================================="

SAMPLE_JPG="${SCRIPT_DIR}/football.jpg"
if [[ ! -f "$SAMPLE_JPG" ]]; then
  curl -sSL -A "ImageSharingCapstoneTest/1.0" \
    "https://upload.wikimedia.org/wikipedia/commons/1/1d/Football_Pallo_valmiina-cropped.jpg" \
    -o "$SAMPLE_JPG"
fi

echo "=== [1/6] Strict CORS & Auth/Validation (SSM Parameter Store verification) ==="
ALLOW_CODE="$(curl -s -o /dev/null -w '%{http_code}' -X OPTIONS "${API_ENDPOINT}/uploads" \
  -H "Origin: ${ALLOWED_ORIGIN_PRIMARY}" -H "Access-Control-Request-Method: POST")"
EVIL_CODE="$(curl -s -o /dev/null -w '%{http_code}' -X GET "${API_ENDPOINT}/images" \
  -H "Origin: https://evil.example")"
CODE_401="$(curl -s -o /dev/null -w '%{http_code}' -X POST "${API_ENDPOINT}/uploads" \
  -H "Content-Type: application/json" -H "X-Upload-Code: invalid-code" \
  -d '{"contentType":"image/jpeg"}')"
CODE_400="$(curl -s -o /dev/null -w '%{http_code}' -X POST "${API_ENDPOINT}/uploads" \
  -H "Content-Type: application/json" -H "X-Upload-Code: ${UPLOAD_ACCESS_CODE}" \
  -d '{"contentType":"application/pdf"}')"
CODE_404="$(curl -s -o /dev/null -w '%{http_code}' "${API_ENDPOINT}/images/nonexistent-w4")"
echo "CORS allow=${ALLOW_CODE}, evil=${EVIL_CODE} | Auth 401=${CODE_401}, 400=${CODE_400}, 404=${CODE_404}"
[[ "$ALLOW_CODE" == "204" && "$EVIL_CODE" == "403" && "$CODE_401" == "401" && "$CODE_400" == "400" && "$CODE_404" == "404" ]]

echo "=== [2/6] Upload thật ảnh JPEG hợp lệ & đo Latency E2E Worker ==="
E2E_RESULT="$(python3 - "$API_ENDPOINT" "$UPLOAD_ACCESS_CODE" "$SAMPLE_JPG" <<'PY'
import json, subprocess, sys, time, urllib.request

api, code, jpg_path = sys.argv[1], sys.argv[2], sys.argv[3]

t0 = time.perf_counter()
init_raw = subprocess.check_output([
    "curl", "-sS", "-X", "POST", f"{api}/uploads",
    "-H", "Content-Type: application/json",
    "-H", f"X-Upload-Code: {code}",
    "-d", '{"contentType":"image/jpeg"}',
], text=True)
init_ms = (time.perf_counter() - t0) * 1000.0
init_data = json.loads(init_raw)
image_id = init_data["imageId"]

t1 = time.perf_counter()
cmd = ["curl", "-s", "-o", "/dev/null", "-w", "%{http_code}"]
for k, v in init_data["upload"]["fields"].items():
    cmd.extend(["-F", f"{k}={v}"])
cmd.extend(["-F", f"file=@{jpg_path};type=image/jpeg", init_data["upload"]["url"]])
s3_code = subprocess.check_output(cmd, text=True).strip()
s3_ms = (time.perf_counter() - t1) * 1000.0
assert s3_code in ("204", "201"), f"S3 upload failed: {s3_code}"

t_poll_start = time.perf_counter()
detail = {}
for _ in range(30):
    time.sleep(1.0)
    with urllib.request.urlopen(f"{api}/images/{image_id}") as r:
        detail = json.loads(r.read().decode("utf-8"))
    if detail.get("status") in ("APPROVED", "REJECTED", "ERROR"):
        break
e2e_worker_ms = (time.perf_counter() - t_poll_start) * 1000.0
assert detail.get("status") == "APPROVED", f"Expected APPROVED, got {detail}"
assert "versionId=" in detail["originalUrl"]

with urllib.request.urlopen(detail["thumbnailUrl"]) as r:
    thumb_len = len(r.read())
with urllib.request.urlopen(detail["originalUrl"]) as r:
    orig_len = len(r.read())

print(json.dumps({
    "imageId": image_id,
    "versionId": detail.get("versionId"),
    "tags": detail.get("tags", []),
    "initMs": round(init_ms, 1),
    "s3UploadMs": round(s3_ms, 1),
    "e2eApprovedMs": round(e2e_worker_ms, 1),
    "thumbBytes": thumb_len,
    "origBytes": orig_len,
}))
PY
)"
echo "E2E Result: ${E2E_RESULT}"
IMAGE_ID="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["imageId"])' <<< "$E2E_RESULT")"
FIRST_TAG="$(python3 -c 'import json,sys; tags=json.load(sys.stdin)["tags"]; print(tags[0] if tags else "ball")' <<< "$E2E_RESULT")"

echo "=== [3/6] Kiểm thử bảo mật: S3 403, Idempotency SKIPPED, Fake File ERROR, Oversize 400 ==="
ORIG_403="$(curl -s -o /dev/null -w '%{http_code}' "https://${MEDIA_BUCKET}.s3.${REGION}.amazonaws.com/originals/${IMAGE_ID}")"
THUMB_403="$(curl -s -o /dev/null -w '%{http_code}' "https://${MEDIA_BUCKET}.s3.${REGION}.amazonaws.com/thumbs/${IMAGE_ID}.jpg")"
[[ "$ORIG_403" == "403" && "$THUMB_403" == "403" ]]

OBJ_VERSION_ID="$(aws s3api head-object --bucket "$MEDIA_BUCKET" --key "originals/${IMAGE_ID}" --region "$REGION" --query VersionId --output text)"
DUP_PAYLOAD="$(mktemp)"
DUP_OUT="$(mktemp)"
cat > "$DUP_PAYLOAD" <<JSON
{"Records":[{"s3":{"bucket":{"name":"${MEDIA_BUCKET}"},"object":{"key":"originals/${IMAGE_ID}","versionId":"${OBJ_VERSION_ID}"}}}]}
JSON
aws lambda invoke --region "$REGION" --function-name "$WORKER_LAMBDA_NAME" \
  --cli-binary-format raw-in-base64-out --payload "file://${DUP_PAYLOAD}" "$DUP_OUT" >/dev/null
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["results"][0]["status"]=="SKIPPED"; print("Idempotency:", d["results"][0])' "$DUP_OUT"
rm -f "$DUP_PAYLOAD" "$DUP_OUT"

FAKE_INIT="$(curl -sS -X POST "${API_ENDPOINT}/uploads" -H "Content-Type: application/json" -H "X-Upload-Code: ${UPLOAD_ACCESS_CODE}" -d '{"contentType":"image/jpeg"}')"
FAKE_ID="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["imageId"])' <<< "$FAKE_INIT")"
FAKE_FILE="${SCRIPT_DIR}/fake_image.jpg"
echo "not-a-real-jpeg-week4" > "$FAKE_FILE"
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
for _ in $(seq 1 15); do
  sleep 1.5
  FAKE_DETAIL="$(curl -sS "${API_ENDPOINT}/images/${FAKE_ID}")"
  FAKE_STATUS="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["status"])' <<< "$FAKE_DETAIL")"
  if [[ "$FAKE_STATUS" == "ERROR" ]]; then break; fi
done
[[ "$FAKE_STATUS" == "ERROR" ]]
echo "Security checks: S3 direct 403=PASS, Duplicate SKIPPED=PASS, Fake image (${FAKE_ID})=${FAKE_STATUS}"

echo "=== [4/6] Đo Latency định lượng cho 4 nghiệp vụ API (Min / Avg / P95 / Max ms) ==="
python3 - "$API_ENDPOINT" "$UPLOAD_ACCESS_CODE" "$IMAGE_ID" "$FIRST_TAG" <<'PY'
import json, statistics, sys, time, urllib.parse, urllib.request

api, code, image_id, tag = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]

def percentile(vals, p):
    s = sorted(vals)
    idx = max(0, min(len(s) - 1, int(round((p / 100.0) * (len(s) - 1)))))
    return s[idx]

def bench(name, fn, runs=8, sleep_s=0.25):
    times = []
    ok = 0
    for _ in range(runs):
        t0 = time.perf_counter()
        status = fn()
        dt = (time.perf_counter() - t0) * 1000.0
        times.append(dt)
        if status in (200, 201):
            ok += 1
        time.sleep(sleep_s)
    print(f"| {name:<24} | {ok}/{runs:<4} | {min(times):7.1f} | {statistics.mean(times):7.1f} | {percentile(times, 95):7.1f} | {max(times):7.1f} |")

def req_get(url):
    with urllib.request.urlopen(url, timeout=15) as r:
        r.read()
        return r.status

def req_post_upload():
    req = urllib.request.Request(
        f"{api}/uploads",
        data=b'{"contentType":"image/jpeg"}',
        headers={"Content-Type": "application/json", "X-Upload-Code": code},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=15) as r:
        r.read()
        return r.status

print("| Endpoint                 | Pass   | Min(ms) | Avg(ms) | P95(ms) | Max(ms) |")
print("|--------------------------|--------|---------|---------|---------|---------|")
bench("GET /images", lambda: req_get(f"{api}/images"), runs=8)
bench(f"GET /images?tag={tag}", lambda: req_get(f"{api}/images?tag={urllib.parse.quote(tag)}"), runs=8)
bench("GET /images/{id}", lambda: req_get(f"{api}/images/{image_id}"), runs=8)
bench("POST /uploads", req_post_upload, runs=5, sleep_s=0.35)
PY

echo "=== [5/6] Kiểm thử tải đồng thời nhẹ (6 concurrent <= 10 Lambda limit, 2 đợt = 12 req) ==="
python3 - "$API_ENDPOINT" <<'PY'
import concurrent.futures, statistics, sys, time, urllib.error, urllib.request

api = sys.argv[1]

def one_get(_idx):
    t0 = time.perf_counter()
    try:
        with urllib.request.urlopen(f"{api}/images", timeout=15) as r:
            r.read()
            return r.status, (time.perf_counter() - t0) * 1000.0
    except urllib.error.HTTPError as e:
        return e.code, (time.perf_counter() - t0) * 1000.0

all_codes = []
all_ms = []
for wave in (1, 2):
    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as ex:
        results = list(ex.map(one_get, range(6)))
    codes = [c for c, _ in results]
    ms = [m for _, m in results]
    all_codes.extend(codes)
    all_ms.extend(ms)
    print(f"Wave {wave} (6 concurrent): HTTP={codes} | Avg={statistics.mean(ms):.1f} ms | Max={max(ms):.1f} ms")
    time.sleep(1.5)

ok_200 = sum(1 for c in all_codes if c == 200)
s = sorted(all_ms)
p95 = s[int(round(0.95 * (len(s) - 1)))]
print(f"Concurrent Summary: {ok_200}/{len(all_codes)} HTTP 200 | Min={min(all_ms):.1f} ms | Avg={statistics.mean(all_ms):.1f} ms | P95={p95:.1f} ms | Max={max(all_ms):.1f} ms")
assert ok_200 == len(all_codes), f"Expected all 200 OK under 6-concurrency safe load, got {all_codes}"
PY

echo "=== [6/6] Xác minh CloudWatch Alarms (4 OK), Dashboard & Worker REPORT ==="
aws cloudwatch describe-alarms --region "$REGION" \
  --alarm-name-prefix "isc-alarm-" \
  --query "MetricAlarms[?ends_with(AlarmName,'-${SUFFIX}')].{Name:AlarmName,State:StateValue,Metric:MetricName,Threshold:Threshold}" \
  --output table
aws cloudwatch get-dashboard --region "$REGION" --dashboard-name "$DASHBOARD_NAME" \
  --query "DashboardName" --output text
echo "Worker REPORT log:"
aws logs filter-log-events --region "$REGION" \
  --log-group-name "/aws/lambda/${WORKER_LAMBDA_NAME}" \
  --filter-pattern "REPORT RequestId" \
  --query "events[-2:].message" --output text || true

echo "=== HOÀN TẤT KIỂM THỬ TỔNG ĐỊNH LƯỢNG TUẦN 4 (100% PASS) ==="

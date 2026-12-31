# Tổng kết Kiểm thử Định lượng, Quản lý Chi phí & Bài học Kinh nghiệm (Tuần 4)

**Đề tài #666:** *Image sharing application with automatic object recognition*  
**Thành viên:** Nguyễn Tất Đô (`24110200`) · Nguyễn Trí Thái (`24110330`)  
**Môi trường kiểm thử thật:** AWS Academy Learner Lab · Account `7943-5149-0850` · Region `us-east-1` · Role `LabRole` · Stack `isc-stack-12310927` · Phiên `31/12/2026` (`16:27 – 19:07 UTC+07`)

---

## 1. Phân tích kết quả kiểm thử tổng định lượng (Testing, Monitoring & Results)

### 1.1. Unit Test tự động trên AWS CloudShell
- **Tổng số ca kiểm thử:** **25 / 25 PASS (`0.082s`, `OK`)** — minh chứng `docs/week-4-evidence/01_unit_tests_week4.png`.
- **Phạm vi bao phủ:** 15 ca lõi Tuần 2 (DynamoDB keys/serialization, presigned POST/GET, gallery/tag search, Pillow RGBA/thumbnail, magic bytes, nhánh `REJECTED`), 8 ca bảo mật/idempotency Tuần 3 (CORS chặt, ẩn URL khi `REJECTED`/`ERROR`, gắn `VersionId`, retry lỗi tạm thời `PROCESSING_ERROR`, chống trùng sau `APPROVED`/`REJECTED`), và 2 ca mới Tuần 4 (đọc mã upload từ **SSM Parameter Store** có cache in-memory và fallback an toàn khi SSM báo lỗi quyền).

### 1.2. Đo Latency 4 nghiệp vụ API & Luồng E2E Worker
Kết quả đo trực tiếp qua `scripts/test_week4_overall.sh` lúc `16:30:11 UTC+07` (`03_overall_latency_and_load_test.png`):

| Endpoint / Nghiệp vụ | Số lần đạt | Min (ms) | Avg (ms) | P95 (ms) | Max (ms) | Nhận xét kỹ thuật |
| :--- | :---: | :---: | :---: | :---: | :---: | :--- |
| `GET /images` (Gallery `FEED#APPROVED`) | 8 / 8 | 33.2 | **42.7** | 59.5 | 59.5 | Truy vấn `Query` trên single-table rất nhanh và ổn định. |
| `GET /images?tag=ball` (Tìm theo tag) | 8 / 8 | 41.5 | **48.1** | 57.1 | 57.1 | `Query` trực tiếp theo `PK = TAG#ball`, độ trễ tương đương Gallery. |
| `GET /images/{id}` (Chi tiết + ký URL) | 8 / 8 | 34.0 | **45.0** | 50.9 | 50.9 | `GetItem` theo khóa chính + sinh 2 presigned GET cục bộ bằng boto3. |
| `POST /uploads` (Auth + Put + Presign POST) | 5 / 5 | 43.2 | **48.7** | 55.2 | 55.2 | Ghi `PENDING` có điều kiện và ký POST policy dưới 50 ms trung bình. |
| **Luồng E2E ảnh JPEG (`football.jpg`, 166.9 KB)** | 1 / 1 | — | **4.201.1** | — | — | Gồm `init=58.6 ms`, `S3 POST=117.5 ms`, Worker xử lý + Rekognition + chu kỳ poll 1s. |

- **Đối chiếu CloudWatch REPORT của Lambda Worker (`512 MB`):**
  - Ảnh xử lý đầy đủ (Moderation + Labels + Pillow thumbnail `37.8 KB` + `TransactWriteItems`): RAM sử dụng tối đa **`105 MB / 512 MB`** (khoảng 20,5% dung lượng cấp phát; cấp 512 MB giúp tăng tỷ lệ vCPU để Pillow và SDK chạy nhanh).
  - Sự kiện S3 lặp (`SKIPPED`, RequestId `81b66163-22ec-41de-a7d1-e6092928881a`): **`8.20 ms`**, `Billed: 9 ms`, `Max Memory Used: 105 MB`.
  - Tệp giả ảnh (`25b673918f25475e82adef6c40df8e9a`, `ERROR: INVALID_IMAGE_FORMAT`, RequestId `f66e157c-5a91-48e2-ae6e-6ff8c057646f`): **`39.40 ms`**, `Billed: 40 ms` — bị chặn ngay tại bước đọc magic bytes trước khi gọi Rekognition.

### 1.3. Kiểm thử tải đồng thời nhẹ (Safe Concurrency Load Test)
Để tuân thủ tuyệt đối ràng buộc **`Lambda ≤ 10 concurrent executions`** của AWS Academy Learner Lab (Mục 2.3), bài test tải bắn **6 request `GET /images` song song** trong 2 đợt (tổng 12 request):

| Đợt kiểm thử | Số luồng song song | Kết quả HTTP | Avg (ms) | Max (ms) | CloudWatch Alarms |
| :--- | :---: | :---: | :---: | :---: | :--- |
| Wave 1 | 6 concurrent | **6 / 6 HTTP 200** | 1.290.9 | 3.549.0 | 4/4 `OK` (`Errors=0`, `Throttles=0`) |
| Wave 2 | 6 concurrent | **6 / 6 HTTP 200** | 1.188.1 | 3.719.9 | 4/4 `OK` (`Errors=0`, `Throttles=0`) |
| **Tổng hợp** | **12 requests** | **12 / 12 (100%)** | **1.239.5** | **3.719.9** *(Min 35.0, P95 3.549.0)* | **Ổn định, 0 lỗi, 0 throttle** |

**Phân tích kết quả đo:**
- Ở luồng tuần tự (warm container), Lambda API phản hồi chỉ **33–59 ms**. Khi tăng lên 6 kết nối đồng thời, AWS Lambda khởi tạo song song thêm các execution environment mới (cold start + TLS handshake + khởi tạo boto3 client), khiến độ trễ P95/Max tăng lên mức ~3,5–3,7 giây trong khi request rơi vào container warm vẫn chỉ mất **35,0 ms**.
- Nhờ cấu hình API Gateway HTTP API throttling **`Rate=5/s, Burst=10`** trong `infra/template.yaml`, toàn bộ 12 request đều được phục vụ thành công **100% HTTP 200** mà không vượt ngưỡng concurrency 10 của Learner Lab và không kích hoạt bất kỳ cảnh báo `Throttles` nào trên CloudWatch Dashboard (`04_cloudwatch_dashboard_and_alarms_week4.png`).

### 1.4. Kiểm chứng Bảo mật & Ràng buộc Learner Lab
- **Strict CORS:** Origin Frontend hợp lệ `OPTIONS` trả `204` đúng header; origin lạ `https://evil.example` trả `403` không có `Access-Control-Allow-Origin`.
- **S3 riêng tư:** Truy cập trực tiếp không ký vào `originals/` và `thumbs/` đều bị từ chối `HTTP 403`.
- **Quản lý bí mật (SSM Parameter Store vs Learner Lab):** Khi chạy `deploy_week4.sh`, script chủ động thử lưu mã demo vào **SSM Parameter Store (`SecureString`)** và ghi nhận thực tế Learner Lab chặn quyền `ssm:PutParameter` trên `voclabs`, từ đó tự động kích hoạt chế độ fallback an toàn bằng CloudFormation parameter `NoEcho` (không in mã demo ra terminal, không lưu Git, xóa sạch `deploy_state.env` sau cleanup). Trong môi trường AWS thương mại, cơ chế đọc SSM `SecureString` kèm cache in-memory đã sẵn sàng hoạt động (đã kiểm chứng bởi 2 unit test riêng).

---

## 2. Báo cáo Chi phí (Cost Explorer), Tối ưu Chi phí & Dọn tài nguyên

### 2.1. Dữ liệu thật từ AWS Cost Explorer (01/12/2026 – 31/12/2026)
Trích xuất trực tiếp từ AWS Cost Explorer Console (`05_cost_explorer_by_service.png`) và Cost Explorer API (`06_cost_explorer_by_tag.png`) cho toàn bộ 4 tuần triển khai trên Account `7943-5149-0850`:

| STT | Dịch vụ AWS | UsageQuantity (Tháng 12/2026) | UnblendedCost (USD) |
| :---: | :--- | :---: | :---: |
| 1 | Amazon Simple Storage Service (S3) | 330,0012 | **$0.000000** |
| 2 | Amazon DynamoDB | 92 | **$0.000000** |
| 3 | AWS CloudFormation | 70 | **$0.000000** |
| 4 | AWS Lambda | 63,4455 | **$0.000000** |
| 5 | Amazon API Gateway | 44,0001 | **$0.000000** |
| 6 | Amazon CloudWatch | 39,0009 | **$0.000000** |
| 7 | Amazon Simple Notification Service (SNS) | 11,0000 | **$0.000000** |
| 8 | Amazon Rekognition | 10 | **$0.000000** |
| 9 | AWS CloudShell | 2,4408 | **$0.000000** |
| 10 | AWS Data Transfer | 0 | **$0.000000** |
| | **Tổng chi phí toàn đợt 4 tuần** | | **`$0.00` (`Used $0 of $50`)** |

- **Theo dõi theo Tag (`Project` / `Owner`):** Toàn bộ **15/15 tài nguyên sống** của stack `isc-stack-12310927` đều được xác nhận mang đủ tag `Project=ImageSharingCapstone` và `Owner=24110200-24110330` qua AWS Resource Groups Tagging API (`06_cost_explorer_by_tag.png`). Trên Cost Explorer Group by Tag `Project`, hệ thống trả về `$0.000000` (lưu ý: Cost Allocation Tags yêu cầu kích hoạt ở tài khoản payer/root của AWS Academy mà sinh viên Learner Lab không có quyền thay đổi).

### 2.2. Sáu biện pháp tối ưu chi phí đã áp dụng
1. **Kiến trúc 100% Serverless (0 EC2, 0 EBS, 0 NAT Gateway, 0 RDS):** Triệt tiêu hoàn toàn chi phí tính theo giờ khi hệ thống nhàn rỗi.
2. **DynamoDB `PAY_PER_REQUEST` + Single-Table `Query`:** Không phải trả phí dung lượng dự phòng (Provisioned RCU/WCU) và tránh hoàn toàn `Scan` tốn nhiều RCU.
3. **Kiểm duyệt trước, gắn nhãn sau (`DetectModerationLabels` → `DetectLabels`) + chặn magic bytes sớm:** Tệp giả ảnh không gọi Rekognition (`$0`), ảnh vi phạm kiểm duyệt không gọi `DetectLabels` và không tạo/lưu thumbnail.
4. **Giới hạn kích thước & vòng đời lưu trữ:** Chặn file > 5 MiB ngay ở tầng S3 Presigned POST policy; thumbnail nén JPEG cạnh dài ≤ 320 px (~37 KB); CloudWatch Log Groups đặt `RetentionInDays: 14` thay vì giữ vô hạn.
5. **Tối ưu cấu hình bộ nhớ Lambda:** Lambda API dùng `256 MB` (đủ nhẹ cho tác vụ I/O), Lambda Worker dùng `512 MB` (tăng tỷ lệ CPU cho Pillow giúp giảm thời gian chạy).
6. **Tự động dựng/dọn một lệnh sau mỗi phiên:** Dùng CloudFormation + `scripts/cleanup_week4.sh` xóa sạch 100% tài nguyên ngay khi xong kiểm thử.

### 2.3. Ước tính chi phí nếu vận hành thực tế (10.000 ảnh/tháng, 50.000 lượt xem)
- **Amazon Rekognition:** 10.000 ảnh × 2 API (`DetectModerationLabels` + `DetectLabels`) × `$0.001`/ảnh ≈ **`$20.00/tháng`** (thành phần chi phí lớn nhất — có thể tiết kiệm bằng tỷ lệ lọc sớm ở bước kiểm duyệt).
- **AWS Lambda + API Gateway HTTP API + DynamoDB On-Demand + S3 (~50 GB):** ≈ **`$1.50 – $2.50/tháng`** (nhờ Free Tier & đơn giá serverless rất thấp).
- **Tổng ước tính quy mô 10.000 ảnh/tháng:** ~**`$22/tháng`**, không cần chi phí duy trì máy chủ 24/7.

### 2.4. Xác nhận dọn tài nguyên cuối đợt
Tại **`2026-12-31 19:07:00 UTC+07`** (`07_cleanup_verify_final.png` & `08_learner_lab_budget_final.png`), toàn bộ 8 nhóm tài nguyên (`CloudFormation stacks`, `API Gateway APIs`, `Lambda functions`, `DynamoDB tables`, `S3 buckets`, `CloudWatch Alarms`, `CloudWatch Dashboards`, `CloudWatch LogGroups`) đều đã trở về **`[]` (0 tài nguyên)** và số dư AWS Academy Learner Lab giữ nguyên **`Used $0 of $50`**.

---

## 3. Các sự cố thực tế đã gặp & Bài học kinh nghiệm (Problems Met & Lessons Learned)

| STT | Giai đoạn | Sự cố thực tế gặp phải | Nguyên nhân & Cách khắc phục | Bài học rút ra |
| :---: | :---: | :--- | :--- | :--- |
| 1 | Tuần 2 | Đóng gói `Pillow` từ máy Windows chạy lỗi `ImportError` trên AWS Lambda Linux. | Thư viện C-extension của `Pillow` khác ABI giữa Windows và Amazon Linux. Chuyển sang tải wheel `manylinux2014_x86_64` cho Python 3.13 ngay trên AWS CloudShell trong script deploy. | Luôn build artifact Lambda khớp kiến trúc & hệ điều hành Linux đích (`manylinux`). |
| 2 | Tuần 3 | Khai báo `NotificationConfiguration` trực tiếp trong `MediaBucket` của CloudFormation dễ tạo vòng lặp phụ thuộc (circular dependency) với `WorkerFunction` & `WorkerS3InvokePermission`. | Tách bước gắn S3 Event Notification (`prefix: originals/`) ra sau khi `aws cloudformation deploy` hoàn tất bằng `aws s3api put-bucket-notification-configuration`. | Thiết kế IaC theo hướng tránh vòng phụ thuộc giữa S3 Bucket và Lambda Permission. |
| 3 | Tuần 3–4 | HTTP API Access Logs không xuất event và `aws ssm put-parameter` bị Learner Lab từ chối quyền. | Chính sách sandbox của AWS Academy Learner Lab giới hạn một số quyền IAM trên `voclabs`/`LabRole`. Thêm cờ `EnableApiAccessLogs` và cơ chế fallback an toàn `NoEcho` trong `deploy_week4.sh` & `api_handler.py`. | Luôn thiết kế kịch bản kiểm chứng quyền thực tế và cơ chế fallback sạch khi triển khai trên môi trường bị giới hạn IAM. |
| 4 | Tuần 2–4 | Xóa S3 bucket bật Versioning bằng `aws s3 rb --force` thất bại vì còn object versions và delete markers. | S3 Versioning giữ lại phiên bản ẩn và delete marker. Viết hàm Python dùng `list-object-versions` + `delete-objects` theo lô 1.000 phần tử trong `cleanup_week*.sh`. | Mọi bucket bật Versioning bắt buộc có quy trình xóa cả `Versions` lẫn `DeleteMarkers`. |
| 5 | Tuần 3 | Worklog ghi ngày 19–21/12 trong khi 10 commit trên GitHub đều đẩy trong 27 phút ngày 22/12 (được GVHD nhắc nhở). | Gom commit sau khi xong hết thay vì đẩy ngay theo từng đầu việc. Ở Tuần 4, nhóm đẩy commit ngay sau từng chặng và đối chiếu 1-1 timestamp `git log --date=iso` vào Worklog. | Commit nhỏ và push ngay khi hoàn thành từng hạng mục giúp lịch sử Git và Worklog minh bạch tuyệt đối. |
| 6 | Tuần 4 | Chạy unit test trên CloudShell phiên mới báo `ModuleNotFoundError: No module named 'PIL'` và lỗi `--user` khi cài pip. | Phiên CloudShell mới dùng Python virtualenv nên không cho cờ `--user`. Bỏ `--user` (`python3 -m pip install --quiet Pillow`) và chạy đạt 25/25 PASS (`0.082s`). | Chuẩn hóa lệnh thiết lập môi trường kiểm thử độc lập với trạng thái máy cục bộ. |
| 7 | Tuần 4 | Sau khi `End Lab` và bật lại phiên mới, tab CloudShell cũ gặp lỗi `AccessDenied (policy/voc-cancel-cred)`. | Cookie phiên AWS cũ đã bị thu hồi sau khi End Lab. Bấm lại nút xanh `AWS` từ Learner Lab để mở phiên Console/CloudShell mới và xác minh toàn bộ tài nguyên về `0`. | Luôn làm mới phiên Console sau khi khởi động lại Learner Lab để tránh lỗi chứng thực cũ. |

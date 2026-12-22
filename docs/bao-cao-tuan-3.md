# Báo cáo tiến độ Tuần 3 · AWS Image Sharing Capstone

**Đề tài:** Ứng dụng chia sẻ ảnh có nhận diện đối tượng và kiểm duyệt nội dung (Image sharing application with automatic object recognition)  
**Môn học:** Điện toán đám mây (AWS Academy) — Năm học 2026–2027  
**Thành viên:** Nguyễn Tất Đô (MSSV `24110200`, GitHub `Blayy23`), Nguyễn Trí Thái (MSSV `24110330`, GitHub `PeterWeeee`)  
**Tổng số giờ làm việc thực tế Tuần 3:** Nguyễn Tất Đô: **9 giờ** · Nguyễn Trí Thái: **9 giờ** · Tổng cộng: **18 giờ**  
**Thời gian thực hiện:** 18/12/2026 – 22/12/2026 (phiên triển khai và kiểm thử thật trên AWS: 22/12/2026, `23:28:28`–`23:37:51` UTC+07)  
**Môi trường:** AWS Academy Learner Lab, Account ID `7943-5149-0850`, Region `us-east-1` (N. Virginia), Execution Role `LabRole`  
**Repository GitHub:** https://github.com/PeterWeeee/image-sharing-capstone  
**Báo cáo Tuần 3:** `docs/bao-cao-tuan-3.md`  
**Thư mục minh chứng:** `docs/week-3-evidence/`

---

## 1. Mục tiêu, kết quả đạt được và phản hồi góp ý Tuần 2

Trong Tuần 3, nhóm thực hiện trọn vẹn phạm vi *"integration, security, monitoring (CloudWatch), and automation/IaC"* và hoàn tất đầy đủ các yêu cầu giảng viên nêu ở mục *III. Việc cần làm tuần 3*:

| Yêu cầu của GVHD sau Tuần 2 | Kết quả thực hiện trong Tuần 3 | Minh chứng đối chiếu |
| --- | --- | --- |
| **Bổ sung CloudWatch Alarms cho Lambda & chụp Dashboard** | Khai báo và triển khai thật **4 CloudWatch Alarms** (`Errors >= 1`, `Throttles >= 1` cho cả Lambda API & Worker, trạng thái `OK`) và **1 CloudWatch Dashboard** (`isc-dashboard-12221628`, 5 widget có số liệu thực tế). | `05_cloudwatch_alarms.png`, `06_cloudwatch_dashboard.png` |
| **Chạy lại unit test kèm ảnh output** | Mở rộng từ 15 lên **23 unit test** và chạy lại trực tiếp trên AWS CloudShell trong phiên Tuần 3 (`2026-12-22 23:28:28 UTC+07`): **23/23 PASS (`0.100s`, `OK`)**. | `01_unit_tests_week3.png` |
| **Nguyễn Tất Đô commit trực tiếp & chia nhỏ commit** | Luân phiên chia nhỏ thành **10 commit** theo từng đầu việc cụ thể; **Đô (`Blayy23`) commit trực tiếp 5 commit** (Worker, 23 unit test, CloudFormation IaC, 3 script Tuần 3, 8 ảnh minh chứng AWS/CloudWatch). | Bảng Mục 2.3 bên dưới |
| **Integration, Security, IaC, tìm tag & hiển thị kiểm duyệt** | Siết CORS chặt theo `ALLOWED_ORIGINS`, API throttling, security headers, retry/idempotency chống trùng sự kiện, CloudFormation `infra/template.yaml` dùng `LabRole`, Frontend hiển thị rõ `APPROVED`/`REJECTED`/`ERROR` và lọc tag không phân biệt hoa thường. | `02`, `03`, `04`, `07`, `08`, `09` |

---

## 2. Bảng tổng hợp phân công, số giờ làm việc và lịch sử commit

### 2.1. Phân công nhiệm vụ (50/50)

| Thành viên | MSSV | GitHub | Vai trò và nhiệm vụ chính trong Tuần 3 | Số giờ cá nhân | Họp nhóm | Tổng số giờ |
| --- | --- | --- | --- | --- | --- | --- |
| **Nguyễn Trí Thái** | `24110330` | `PeterWeeee` | Siết CORS chặt theo `ALLOWED_ORIGINS`, security headers & JSON structured log trong `lambda/api_handler.py`; hoàn thiện Frontend hiển thị trạng thái `APPROVED`/`REJECTED`/`ERROR`, tra cứu `imageId` & bộ lọc tag; kiểm thử E2E trên trình duyệt Brave; cập nhật `README.md`, `docs/nguon-anh.md` và tổng hợp báo cáo Tuần 3. | 8 giờ | 1 giờ | **9 giờ** |
| **Nguyễn Tất Đô** | `24110200` | `Blayy23` | Nâng cấp `lambda/worker_handler.py` (retry lỗi tạm thời, khóa chống trùng sau `APPROVED`/`REJECTED`, JSON logs); mở rộng bộ 23 unit test (`tests/`); viết CloudFormation IaC `infra/template.yaml` (`LabRole`, throttling, 4 CloudWatch Alarms, Dashboard); viết 3 script `scripts/*_week3.sh`; triển khai, kiểm thử AWS, chụp minh chứng CloudWatch/cleanup và kiểm kê chi phí. | 8 giờ | 1 giờ | **9 giờ** |
| **Tổng cộng** | | | | **16 giờ** | **2 giờ** | **18 giờ** |

### 2.2. Nhật ký công việc (Worklog theo ngày)

| Ngày | Thành viên | Nội dung công việc | Thời lượng |
| --- | --- | --- | --- |
| 18/12/2026 | Nguyễn Trí Thái | Rà soát góp ý Tuần 2, thiết kế cơ chế CORS chặt theo `ALLOWED_ORIGINS`, security headers và nâng cấp `lambda/api_handler.py` (commit `b155bf0`). | 2,5 giờ |
| 18/12/2026 | Nguyễn Tất Đô | Thiết kế điều kiện retry/idempotency trong DynamoDB, nâng cấp `lambda/worker_handler.py` ghi JSON structured log kèm `imageId`/`versionId`/`requestId` (commit `30c87cb`). | 2,5 giờ |
| 19/12/2026 | Nguyễn Trí Thái | Nâng cấp giao diện Frontend (`index.html`, `styles.css`, `app.js`): hộp thông báo kiểm duyệt/lỗi, ô tra cứu `imageId`, badge lọc tag và xử lý lỗi `401`/`403`/`429` (commit `d6ca629`). | 2,5 giờ |
| 19/12/2026 | Nguyễn Tất Đô | Mở rộng bộ unit test từ 15 lên 23 ca (`tests/fakes.py`, `test_api_handler.py`, `test_worker_handler.py`) kiểm tra CORS chặt, retry, lỗi vĩnh viễn, chống trùng `REJECTED`, `VersionId` (commit `dbd9992`). | 2,5 giờ |
| 20/12/2026 | Nguyễn Tất Đô | Viết CloudFormation template `infra/template.yaml` dùng `LabRole`, API throttling, Log Groups, 4 CloudWatch Alarms & Dashboard (commit `d03f187`). | 2 giờ |
| 21/12/2026 | Nguyễn Tất Đô | Viết bộ 3 script tự động hóa CloudShell (`scripts/deploy_week3.sh`, `test_week3.sh`, `cleanup_week3.sh`, commit `dcc2793`), chuẩn bị quy trình kiểm thử và dọn stack sạch. | 1 giờ |
| 21/12/2026 | Nguyễn Trí Thái | Cập nhật `README.md` và `docs/nguon-anh.md` (commit `ba4a3dc`); rà soát kịch bản kiểm thử E2E trên trình duyệt và đối chiếu ma trận ca test. | 1 giờ |
| 22/12/2026 | Nguyễn Tất Đô | Chạy lại 23/23 unit test trên CloudShell, triển khai `isc-stack-12221628`, chạy 10/10 ca `test_week3.sh`, chụp Alarms/Dashboard/Logs, dọn sạch về `0` (`Used $0 of $50`), commit 8 ảnh minh chứng (`71e8a97`) và họp nhóm tổng kết. | 1 giờ |
| 22/12/2026 | Nguyễn Trí Thái | Kiểm thử E2E Frontend trên trình duyệt Brave (`APPROVED`, lọc tag `BALL`, tra cứu lỗi `INVALID_IMAGE_FORMAT`), commit ảnh minh chứng (`bbdf5d6`), cập nhật báo cáo Tuần 3 và họp nhóm tổng kết. | 1 giờ |
| **Tổng cộng** | **2 thành viên** | *(Trong đó mỗi người gồm 8 giờ cá nhân + 1 giờ họp nhóm)* | **18 giờ** |

*(Ghi chú: Toàn bộ số giờ công trên là thời gian làm việc thực tế của hai thành viên đã được xác nhận, trong đó các buổi họp nhóm và phiên kiểm thử phối hợp ngày 22/12/2026 được tính đúng phần tham gia thực tế của từng người.)*

### 2.3. Lịch sử commit chia nhỏ luân phiên trong Tuần 3

| STT | Commit SHA | Tác giả GitHub | Nội dung công việc cụ thể |
| --- | --- | --- | --- |
| 1 | `b155bf0` | `PeterWeeee` (Thái) | Siết CORS chặt `ALLOWED_ORIGINS`, security headers & JSON structured log trong `lambda/api_handler.py`. |
| 2 | `30c87cb` | `Blayy23` (Đô) | Nâng cấp điều kiện retry/idempotency, lưu `versionId` khi `REJECTED` & JSON log trong `lambda/worker_handler.py`. |
| 3 | `d6ca629` | `PeterWeeee` (Thái) | Hoàn thiện Frontend hiển thị kiểm duyệt/lỗi, tra cứu `imageId` & badge lọc tag. |
| 4 | `dbd9992` | `Blayy23` (Đô) | Mở rộng bộ unit test từ 15 lên 23 ca (`tests/`). |
| 5 | `d03f187` | `Blayy23` (Đô) | Tạo CloudFormation IaC `infra/template.yaml` dùng `LabRole`, 4 Alarms & 1 Dashboard. |
| 6 | `dcc2793` | `Blayy23` (Đô) | Tạo bộ 3 script CloudShell `deploy_week3.sh`, `test_week3.sh`, `cleanup_week3.sh` & cập nhật `.gitignore`. |
| 7 | `ba4a3dc` | `PeterWeeee` (Thái) | Cập nhật `README.md` (Hồ sơ Tuần 3) & `docs/nguon-anh.md` (ghi chú fixture Pillow). |
| 8 | `71e8a97` | `Blayy23` (Đô) | Bổ sung 8 ảnh minh chứng AWS (`01`, `02`, `03`, `05`, `06`, `07`, `08`, `09`) trong `docs/week-3-evidence/`. |
| 9 | `bbdf5d6` | `PeterWeeee` (Thái) | Bổ sung ảnh minh chứng Frontend E2E (`04_frontend_e2e_integration.png`). |
| 10 | *(commit hiện tại)* | `PeterWeeee` (Thái) | Hoàn thiện `docs/bao-cao-tuan-3.md` và liên kết báo cáo trong `README.md`. |

---

## 3. Chi tiết triển khai, kiểm thử và giám sát CloudWatch trên AWS Learner Lab

### 3.1. Tài nguyên CloudFormation Stack `isc-stack-12221628` (Tag: `Project=ImageSharingCapstone`, `Owner=24110200-24110330`)

Triển khai thành công ngay lần đầu bằng `aws cloudformation deploy` (`DEPLOY_MODE=cfn`, `Access Logs: true`, `DEP_RC=0`, sử dụng sẵn `arn:aws:iam::794351490850:role/LabRole`, **không** tạo IAM role/user mới):

| Dịch vụ | Tên / Định danh tài nguyên (`12221628`) | Cấu hình chính Tuần 3 |
| --- | --- | --- |
| **CloudFormation** | `isc-stack-12221628` | `CREATE_COMPLETE` từ `infra/template.yaml` (đã qua `validate-template`). |
| **API Gateway HTTP API** | `https://luirzwo8h4.execute-api.us-east-1.amazonaws.com` | CORS chặt theo `ALLOWED_ORIGINS`, 3 routes (`POST /uploads`, `GET /images`, `GET /images/{id}`), Throttling `Rate=10/s`, `Burst=20`, Access Log Group `/aws/apigateway/isc-http-api-12221628`. |
| **AWS Lambda (API)** | `isc-api-12221628` | `python3.13`, `LabRole`, 256 MB, timeout 15s, `ALLOWED_ORIGINS`, Log Group retention 14 ngày. |
| **AWS Lambda (Worker)** | `isc-worker-12221628` | `python3.13`, `LabRole`, 512 MB, timeout 60s, đóng gói kèm `Pillow` Linux wheel (`manylinux2014_x86_64`), Log Group retention 14 ngày. |
| **Amazon DynamoDB** | `isc-images-12221628` | Single-table `PK`/`SK`, `PAY_PER_REQUEST`, `TransactWriteItems` & điều kiện retryable `PROCESSING_ERROR`. |
| **Amazon S3 (Media)** | `isc-media-794351490850-12221628` | Private (Block all public access), Versioning `Enabled`, SSE-S3 `AES256`, CORS chặt, Event Notification `TriggerWorkerOnOriginals` (`originals/`). |
| **Amazon S3 (Frontend)** | `isc-web-794351490850-12221628` | Static site HTTPS `https://isc-web-794351490850-12221628.s3.us-east-1.amazonaws.com/index.html`. |
| **CloudWatch Alarms (4)** | `isc-alarm-api-errors-12221628`, `isc-alarm-api-throttles-12221628`, `isc-alarm-worker-errors-12221628`, `isc-alarm-worker-throttles-12221628` | Metric `Errors` / `Throttles` (`Sum >= 1` trong 60s, `TreatMissingData: notBreaching`). Cả 4 ở trạng thái **`OK`**. |
| **CloudWatch Dashboard** | `isc-dashboard-12221628` | 5 widget: Lambda Invocations & Errors, Lambda Duration (ms), Lambda Throttles, API Gateway Count/4XX/5XX/Latency, Lambda CloudWatch Alarms Status. |

### 3.2. Kết quả kiểm thử (Unit Tests + 10 nhóm ca AWS + Frontend E2E)

- **Unit tests chạy lại trên AWS CloudShell (`22/12/2026 23:28:28 UTC+07`):** **23/23 PASS (`0.100s`, `OK`)** — gồm 15 ca Tuần 2 và 8 ca mới Tuần 3 (CORS chặt cho phép/chặn origin lạ, `GET` ảnh `REJECTED`/`ERROR` ẩn URL, bind `VersionId` & chặn `limit` lỗi, retry lỗi tạm thời, không retry lỗi định dạng vĩnh viễn, chống trùng sau `REJECTED`).
- **Kiểm thử tích hợp & bảo mật thật trên AWS (`scripts/test_week3.sh`):** **10/10 PASS (`TEST_RC=0_10`)**:
  1. **Strict CORS:** Origin Frontend hợp lệ `OPTIONS` trả `204` + đúng `access-control-allow-origin`; origin lạ `https://evil.example` trả `403` và **không** có header `Access-Control-Allow-Origin`.
  2. **Auth & Validation:** Sai mã demo `401`, sai `contentType` `400`, ID không tồn tại `404`.
  3. **Upload hợp lệ (`football.jpg`, CC BY-SA 3.0):** `imageId: 2fb57752d5d749ab9daffe16ef499965`, `VersionId: XZWTXyXVk5esKmClkc_rh4.Lwqfh.86E`, S3 POST `204`, `APPROVED`, tags `['ball', 'football', 'soccer', 'soccer ball', 'sport']`, thumbnail `37.849` bytes (`HTTP 200`), original versioned `166.898` bytes (`HTTP 200`).
  4. **S3 riêng tư:** Truy cập thẳng `originals/` và `thumbs/` không ký đều trả `HTTP 403`.
  5. **Gallery & Search:** Gallery `1`, tag thường `1`, tag HOA `1`, tag không tồn tại `0`.
  6. **Chống trùng sự kiện (Idempotency):** Gọi lặp Worker với đúng `bucket`/`key`/`versionId` của ảnh đã duyệt → trả `SKIPPED` (`DUPLICATE_OR_MISSING_META`), số item trong `FEED#APPROVED` vẫn bằng **`1`**.
  7. **Tệp giả ảnh `.jpg`:** `imageId: 36ffa8f6dd9549cfba38e49f7760c548` → Worker chặn ở bước magic bytes (`ERROR: INVALID_IMAGE_FORMAT`), không cấp URL xem.
  8. **Tệp > 5 MiB (`6 MiB`):** S3 Presigned POST từ chối `HTTP 400`.
  9. **Presigned POST hết hạn:** Form `ExpiresIn=2` gửi sau `4` giây → S3 từ chối `HTTP 403`.
  10. **CloudWatch:** Xác nhận 4/4 Alarm ở trạng thái `OK`, Dashboard `isc-dashboard-12221628` tồn tại và log JSON chứa `imageId` + Rekognition `requestId`.
- **Kiểm thử E2E trên trình duyệt Brave (HTTPS):**
  - Upload thật `football.jpg` (`imageId: b59e4ae0aaf547c9a269cd7b19fe6eb8`, `296 × 285 px`, `APPROVED`), hiển thị thumbnail + 5 tag chips.
  - Nhập `BALL` lọc tag → hiện badge `Đang lọc tag: ball` và `2` ảnh đã duyệt.
  - Tra cứu `36ffa8f6dd9549cfba38e49f7760c548` qua ô *Tra cứu trạng thái theo mã ảnh* → hiện badge `ERROR`, hộp thông báo `Xử lý thất bại (INVALID_IMAGE_FORMAT)` và ẩn hoàn toàn khung preview.
- **Đối chiếu CloudWatch Structured Logs thật (`2fb57752d5d749ab9daffe16ef499965`):**
  - **Lambda API:** `POST /uploads` (`201`) → Lambda RequestId `2737324e-7130-49c1-ba95-c85a6b37e3d3`, API RequestId `Iy7eKiRlIAMEY9Q=`; `GET` (`PENDING`) → `5bf24f8d-20bf-414b-9599-84ece468b9d6`; `GET` (`APPROVED`) → `2a6851fd-a51f-4a90-a0cf-1db30c306fa4`.
  - **Lambda Worker:** `DetectModerationLabels` (`requestId: b79a1a0c-b476-40ee-8460-2ee59f2f2803`, `count: 0`); `DetectLabels` (`requestId: b46c6679-56e6-4499-a95f-1b93d04454ca`, `tagsCount: 5`); `REPORT RequestId: d78ba4f1-e604-45e3-ae9c-0c3912663cb8` (`Duration: 2480.20 ms`, `Billed: 2635 ms`, `Max Memory Used: 105 MB / 512 MB`, `Init: 154.67 ms`); Duplicate `SKIPPED` (`8bd8d8a1-bedf-41ab-8045-0c43acaafce3`, `Duration: 8.64 ms`).
  - *Ghi chú trung thực:* Log group `/aws/apigateway/isc-http-api-12221628` được CloudFormation tạo thành công nhưng chưa trả event khi truy vấn tại `23:36:25 UTC+07` do giới hạn cơ chế ghi access log của HTTP API trong môi trường Learner Lab (toàn bộ request vẫn được giám sát đầy đủ qua CloudWatch Metrics `AWS/ApiGateway` trên Dashboard và log JSON ở Lambda API).

### 3.3. Bộ 9 ảnh minh chứng (`docs/week-3-evidence/`)

| STT | Tệp minh chứng | Nội dung thể hiện |
| --- | --- | --- |
| 01 | [01_unit_tests_week3.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-3-evidence/01_unit_tests_week3.png) | Output chạy lại **23/23 unit test PASS** trên CloudShell (`7943-5149-0850`, `us-east-1`, `23:28:28 UTC+07`). |
| 02 | [02_iac_cloudformation_deploy.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-3-evidence/02_iac_cloudformation_deploy.png) | `deploy_week3.sh` validate & triển khai stack `isc-stack-12221628` (`cfn`, `Access Logs: true`, `DEP_RC=0`). |
| 03 | [03_security_cors_and_edge_tests.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-3-evidence/03_security_cors_and_edge_tests.png) | Kết quả **10/10 ca `test_week3.sh`** (Strict CORS, S3 `403`, idempotency `SKIPPED`, fake image, oversize, expired POST `403`, bảng 4 Alarms `OK`). |
| 04 | [04_frontend_e2e_integration.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-3-evidence/04_frontend_e2e_integration.png) | Trình duyệt Brave: upload thật `APPROVED`, thumbnail, 5 tag chips, lọc `BALL` (`2` ảnh), mã demo được che dấu chấm. |
| 05 | [05_cloudwatch_alarms.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-3-evidence/05_cloudwatch_alarms.png) | CloudWatch Console hiển thị đủ **4 Alarms `OK`** (`Errors`/`Throttles` của Lambda API & Worker). |
| 06 | [06_cloudwatch_dashboard.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-3-evidence/06_cloudwatch_dashboard.png) | **CloudWatch Dashboard `isc-dashboard-12221628`** (khung `1h`) có điểm dữ liệu thực tế trên các biểu đồ Lambda & API Gateway. |
| 07 | [07_cloudwatch_structured_logs.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-3-evidence/07_cloudwatch_structured_logs.png) | JSON structured logs (Lambda API, Worker, Rekognition `RequestId` moderation/labels, `REPORT` duration/RAM, `SKIPPED`). |
| 08 | [08_cleanup_verify_week3.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-3-evidence/08_cleanup_verify_week3.png) | `cleanup_week3.sh` lúc `23:37:51 UTC+07` xác nhận stack, API, Lambda, DynamoDB, S3, Alarms, Dashboard & Log Groups về `0`. |
| 09 | [09_learner_lab_budget_week3.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-3-evidence/09_learner_lab_budget_week3.png) | Trạng thái Learner Lab cuối buổi (`AWS` xanh, `Used $0 of $50`). |

---

## 4. Dọn tài nguyên, bảo mật và chi phí

- **Dọn tài nguyên:** `scripts/cleanup_week3.sh` đã xóa toàn bộ object versions & delete markers trong cả 3 S3 bucket (`media`, `web`, `artifacts`), xóa CloudFormation stack `isc-stack-12221628`, xóa vét phòng hờ các tài nguyên API Gateway/Lambda/DynamoDB/CloudWatch và xác nhận mọi danh sách `isc-*` cùng Log Groups đều rỗng tại `23:37:51 UTC+07`.
- **Bảo mật:** Mã upload demo chỉ nằm tạm trong `scripts/deploy_state.env` (được chặn trong `.gitignore`, đã xóa sau cleanup) và `sessionStorage` trên trình duyệt. Toàn bộ mã nguồn, commit, log và 9 ảnh minh chứng đều không chứa credential, session token, mã demo hay presigned URL còn hiệu lực. Các commit dùng địa chỉ email `noreply` của GitHub.
- **Chi phí:** Learner Lab hiển thị **`Used $0 of $50`** sau khi dọn sạch tài nguyên.

---

## 5. Khai báo sử dụng AI

| Hạng mục | Khai báo trung thực |
| --- | --- |
| **Công cụ AI** | Google Antigravity (mô hình Gemini) |
| **Vai trò chính của AI** | AI chủ yếu đảm nhận vai trò **hướng dẫn, gợi ý phương án kỹ thuật, tra cứu cú pháp CloudFormation/CloudWatch/AWS CLI và hỗ trợ rà soát** lỗi logic, cấu trúc bảo mật CORS/retry và định dạng báo cáo. |
| **Prompt tổng hợp** | *"Hướng dẫn và rà soát lộ trình Tuần 3 cho đồ án AWS Image Sharing Capstone theo nhận xét GVHD sau Tuần 2: gợi ý cách siết CORS chặt theo origin, điều kiện retry/idempotency cho Worker, cấu trúc CloudFormation dùng LabRole kèm CloudWatch Alarms & Dashboard, các ca kiểm thử bảo mật và cách chia nhỏ commit luân phiên cho hai thành viên."* |
| **Phần sinh viên trực tiếp thực hiện** | Hai sinh viên thực hiện phần lớn công việc thực tế: chốt kiến trúc & các phương án kỹ thuật phù hợp ràng buộc Learner Lab (`LabRole`, không tạo IAM role/user mới, tránh vòng phụ thuộc S3 Notification), hoàn thiện và chỉnh sửa mã nguồn Lambda API/Worker, Frontend, bộ 23 unit test, template CloudFormation và bộ 3 script CloudShell; trực tiếp mở và vận hành AWS Academy Learner Lab (`us-east-1`), chạy lại 23/23 unit test, triển khai `isc-stack-12221628`, thực thi 10/10 ca kiểm thử bảo mật và E2E trên trình duyệt Brave, đối chiếu CloudWatch Alarms/Dashboard/Logs, chụp và kiểm duyệt 9 ảnh minh chứng không lộ bí mật, dọn sạch tài nguyên về `$0/50`, luân phiên quản lý các commit GitHub và biên tập báo cáo Tuần 3. |

---

## 6. Kết luận và kế hoạch Tuần 4

- **Kết luận Tuần 3:** Toàn bộ hệ thống đã đạt chuẩn tích hợp end-to-end, bảo mật (CORS chặt, S3 private, hết hạn presigned POST, chặn file giả/quá cỡ, chống trùng sự kiện), giám sát chủ động (4 CloudWatch Alarms `OK` + Dashboard có dữ liệu thật + JSON structured logs) và tự động hóa IaC (CloudFormation + script dựng/dọn một lệnh dùng `LabRole`). Cả hai thành viên đều hoàn thành **9 giờ/người** và luân phiên chia nhỏ commit minh bạch.
- **Kế hoạch Tuần 4 (Kiểm thử tổng, chi phí & bàn giao):**
  - Chạy lượt kiểm thử cuối cùng phục vụ quay **video demo ≤ 10 phút** (sơ đồ & môi trường → upload & tag/thumbnail → tìm tag & ca lỗi/kiểm duyệt → DynamoDB & CloudWatch Alarms/Dashboard → chi phí & dọn dẹp).
  - Kiểm kê tổng hợp chi phí cuối đợt, rà soát lại toàn bộ repo GitHub, hoàn thiện báo cáo tổng kết cuối kỳ và diễn tập vấn đáp cho cả hai thành viên.

---

## 7. Danh mục minh chứng trên GitHub

- Repository chính: https://github.com/PeterWeeee/image-sharing-capstone
- Báo cáo Tuần 3: https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/bao-cao-tuan-3.md
- CloudFormation IaC & Script Tuần 3: https://github.com/PeterWeeee/image-sharing-capstone/blob/main/infra/template.yaml · https://github.com/PeterWeeee/image-sharing-capstone/tree/main/scripts
- Mã nguồn Lambda, Frontend & 23 Unit Tests: https://github.com/PeterWeeee/image-sharing-capstone/tree/main/lambda · https://github.com/PeterWeeee/image-sharing-capstone/tree/main/frontend · https://github.com/PeterWeeee/image-sharing-capstone/tree/main/tests
- Thư mục ảnh minh chứng Tuần 3: https://github.com/PeterWeeee/image-sharing-capstone/tree/main/docs/week-3-evidence

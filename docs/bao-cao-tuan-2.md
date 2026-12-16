# Báo cáo tiến độ Tuần 2 · AWS Image Sharing Capstone

**Đề tài:** Ứng dụng chia sẻ ảnh có nhận diện đối tượng và kiểm duyệt nội dung (Image sharing application with automatic object recognition)  
**Môn học:** Điện toán đám mây (AWS Academy) — Năm học 2026–2027  
**Thành viên:** Nguyễn Tất Đô (MSSV `24110200`), Nguyễn Trí Thái (MSSV `24110330`)  
**Tổng số giờ làm việc thực tế Tuần 2:** Nguyễn Tất Đô: **9 giờ** · Nguyễn Trí Thái: **9 giờ** · Tổng cộng: **18 giờ**  
**Thời gian thực hiện:** 14/12/2026 – 17/12/2026 (phiên triển khai và kiểm thử thật trên AWS: 17/12/2026, `02:08:42`–`02:29:21` UTC+07)  
**Môi trường:** AWS Academy Learner Lab, Account ID `7943-5149-0850`, Region `us-east-1` (N. Virginia), Execution Role `LabRole`  
**Repository GitHub:** https://github.com/PeterWeeee/image-sharing-capstone  
**Báo cáo Tuần 2:** `docs/bao-cao-tuan-2.md`  
**Thư mục minh chứng:** `docs/week-2-evidence/`

---

## 1. Mục tiêu và kết quả đạt được trong Tuần 2

Trong Tuần 2, nhóm đã hiện thực hóa đầy đủ các thành phần lõi theo thiết kế đã chốt ở Tuần 1 (`docs/kien-truc.md`, `docs/api.md`), triển khai và kiểm thử thành công trên AWS Academy Learner Lab (`us-east-1`, `LabRole`), sau đó dọn sạch toàn bộ tài nguyên thử nghiệm.

Các kết quả chính đạt được:
- Xây dựng hoàn chỉnh mã nguồn **Lambda API** (`lambda/api_handler.py`) và module dùng chung (`lambda/common.py`) hỗ trợ `POST /uploads`, `GET /images`, `GET /images/{id}`, `GET /images?tag=...`, cấp presigned POST/GET ngắn hạn và cấu hình CORS.
- Xây dựng hoàn chỉnh mã nguồn **Lambda Worker** (`lambda/worker_handler.py`) xử lý bất đồng bộ từ S3 Trigger: kiểm tra magic bytes JPEG/PNG và kích thước `80–4.096 px`, gọi `Amazon Rekognition` (`DetectModerationLabels` ngưỡng 70% trước, `DetectLabels` tối đa 8 nhãn ≥ 75%), tạo thumbnail JPEG ≤ 320 px bằng `Pillow` và cập nhật trạng thái vào DynamoDB bằng `TransactWriteItems` chống trùng sự kiện.
- Xây dựng giao diện **Frontend** (`frontend/index.html`, `styles.css`, `app.js`) cho phép cấu hình phiên trình duyệt, upload ảnh trực tiếp lên S3 bằng `FormData`, tự động polling trạng thái, hiển thị thumbnail/tag và tìm kiếm theo tag.
- Viết bộ **15 unit test cục bộ** (`tests/`) với client giả lập và chạy đạt **15/15 PASS**.
- Viết bộ 3 script tự động hóa cho AWS CloudShell (`scripts/deploy_week2.sh`, `scripts/test_week2.sh`, `scripts/cleanup_week2.sh`) kèm đóng gói `Pillow` chuẩn Linux (`manylinux2014_x86_64`, Python 3.13) và gắn tag bắt buộc `Project=ImageSharingCapstone`, `Owner=24110200-24110330`.
- Triển khai thật trên Learner Lab (`Account ID: 7943-5149-0850`, `us-east-1`), chạy đạt **9/9 ca kiểm thử tự động** và kiểm thử upload/tìm kiếm trực tiếp trên trình duyệt Brave, lưu 9 ảnh minh chứng và dọn sạch 100% tài nguyên (`Used $0 of $50`).

---

## 2. Bảng tổng hợp phân công và số giờ làm việc

### 2.1. Phân công nhiệm vụ (50/50)

| Thành viên | MSSV | Vai trò và nhiệm vụ chính trong Tuần 2 | Số giờ cá nhân | Họp nhóm | Tổng số giờ |
| --- | --- | --- | --- | --- | --- |
| **Nguyễn Trí Thái** | `24110330` | Thiết kế bảng **DynamoDB** single-table (`PK`/`SK`), viết **Lambda API** (`POST /uploads`, `GET /images`, `GET /images/{id}`, `GET /images?tag=...`, presigned POST/GET), dựng **API Gateway HTTP API** + CORS, hoàn thiện **Frontend** trên S3, viết unit test API, kiểm thử API & giao diện, quản lý GitHub và tổng hợp báo cáo. | 8 giờ | 1 giờ | **9 giờ** |
| **Nguyễn Tất Đô** | `24110200` | Dựng hạ tầng **S3 Media riêng tư** (Block Public Access, Versioning, SSE-S3, CORS, Tagging), gắn **S3 Event Notification** prefix `originals/`, viết **Lambda Worker** (xác thực magic bytes, `Rekognition` moderation + labels, đóng gói `Pillow` tạo thumbnail ≤ 320 px, `TransactWriteItems`), viết **script deploy/test/cleanup**, theo dõi **CloudWatch Logs**, dọn tài nguyên và kiểm kê chi phí. | 8 giờ | 1 giờ | **9 giờ** |
| **Tổng cộng** | | | **16 giờ** | **2 giờ** | **18 giờ** |

*Ghi chú điều chỉnh phân công:* So với dự kiến ở báo cáo Tuần 1, từ Tuần 2 nhóm thống nhất điều chỉnh cân bằng khối lượng 50/50 bằng cách chuyển mảng API Gateway và Lambda API sang Nguyễn Trí Thái (đồng bộ cùng DynamoDB và Frontend), trong khi Nguyễn Tất Đô phụ trách trọn vẹn mảng S3 Media riêng tư, S3 Trigger, Lambda Worker (Rekognition + Pillow), CloudWatch và bộ script triển khai/dọn dẹp tài nguyên.

### 2.2. Nhật ký công việc (Worklog theo ngày)

| Ngày | Thành viên | Nội dung công việc | Thời lượng |
| --- | --- | --- | --- |
| 14/12/2026 | Nguyễn Trí Thái | Thiết kế chi tiết schema DynamoDB single-table (`IMAGE#`, `FEED#APPROVED`, `TAG#`) và viết `lambda/api_handler.py` (4 endpoint + CORS + presigned POST/GET). | 3 giờ |
| 14/12/2026 | Nguyễn Tất Đô | Thiết kế luồng xử lý bất đồng bộ, viết `lambda/common.py` và `lambda/worker_handler.py` (kiểm tra magic bytes, Rekognition, Pillow thumbnail, chống trùng sự kiện). | 3 giờ |
| 15/12/2026 | Nguyễn Trí Thái | Xây dựng giao diện Frontend (`frontend/index.html`, `styles.css`, `app.js`) và viết bộ unit test cục bộ cho API + common (`tests/`), chạy đạt 15/15 test. | 2,5 giờ |
| 15/12/2026 | Nguyễn Tất Đô | Viết bộ 3 Bash script cho CloudShell (`scripts/deploy_week2.sh`, `test_week2.sh`, `cleanup_week2.sh`), cấu hình đóng gói wheel `Pillow` Linux Python 3.13 và quy ước tagging. | 2,5 giờ |
| 16/12/2026 | Nguyễn Tất Đô | Triển khai hạ tầng thật trên Learner Lab (`us-east-1`, `LabRole`), cấu hình S3 Trigger `originals/`, chạy 9 ca `test_week2.sh`, đối chiếu CloudWatch Logs và chạy `cleanup_week2.sh`. | 2,5 giờ |
| 16/12/2026 | Nguyễn Trí Thái | Kiểm tra API Gateway HTTP API, truy vấn DynamoDB `Query`/`Scan`, thực hiện upload `football.jpg` và lọc tag trực tiếp trên trình duyệt Brave qua HTTPS. | 2,5 giờ |
| 17/12/2026 | Nguyễn Trí Thái | Họp nhóm rà soát tích hợp, lưu 9 ảnh minh chứng vào `docs/week-2-evidence/`, đẩy commit sạch lên GitHub và tổng hợp báo cáo Tuần 2. | 1 giờ |
| 17/12/2026 | Nguyễn Tất Đô | Họp nhóm rà soát tích hợp, xác nhận tài nguyên đã dọn về 0 (`Used $0 of $50`) và cập nhật tài liệu ôn tập vấn đáp Tuần 2. | 1 giờ |
| **Tổng cộng** | **2 thành viên** | | **18 giờ** |

---

## 3. Chi tiết triển khai và kết quả kiểm thử trên AWS Learner Lab

### 3.1. Danh sách tài nguyên đã triển khai (gắn tag `Project=ImageSharingCapstone`, `Owner=24110200-24110330`)

| Dịch vụ | Tên / Định danh tài nguyên trong phiên `12161908` | Cấu hình chính |
| --- | --- | --- |
| **Amazon API Gateway** | `isc-http-api-12161908` (`ApiId: hbv2nysqj8`) | HTTP API v2, stage `$default` auto-deploy, CORS (`GET`, `POST`, `OPTIONS`), 3 routes (`POST /uploads`, `GET /images`, `GET /images/{id}`). |
| **AWS Lambda (API)** | `isc-api-12161908` | Runtime `python3.13`, Role `LabRole`, 256 MB, timeout 15s, biến môi trường `TABLE_NAME`, `MEDIA_BUCKET`, `UPLOAD_ACCESS_CODE`. |
| **AWS Lambda (Worker)** | `isc-worker-12161908` | Runtime `python3.13`, Role `LabRole`, 512 MB, timeout 60s, đóng gói kèm `Pillow` wheel Linux (`manylinux2014_x86_64`). |
| **Amazon DynamoDB** | `isc-images-12161908` | Single-table khóa chuỗi `PK` + `SK`, chế độ `PAY_PER_REQUEST` (on-demand). |
| **Amazon S3 (Media)** | `isc-media-794351490850-12161908` | Private (Block all public access), Versioning `Enabled`, SSE-S3 (`AES256`), CORS cho presigned POST/GET, Event Notification `TriggerWorkerOnOriginals` (`s3:ObjectCreated:*`, prefix `originals/`). |
| **Amazon S3 (Frontend)** | `isc-web-794351490850-12161908` | Static hosting chứa `index.html`, `styles.css`, `app.js`. |

### 3.2. Kết quả kiểm thử cục bộ & kiểm thử thật trên AWS

- **Unit test cục bộ (`python -m unittest discover -s tests -v`):** **15/15 PASS** (trong `0.138s`).
- **Kiểm thử tự động trên AWS (`scripts/test_week2.sh`):** **9/9 ca đạt**:
  1. Sai mã upload demo → `HTTP 401`.
  2. Sai `contentType` (`application/pdf`) → `HTTP 400`.
  3. ID ảnh không tồn tại → `HTTP 404`.
  4. Upload `football.jpg` hợp lệ (`166.898` bytes, CC BY-SA 3.0) → `POST /uploads` trả `201` (`imageId: 549a3c0b4f6a4ada9cae45b3dcafee65`), S3 Presigned POST trả `204`, Worker chuyển `PENDING → APPROVED`, tạo thumbnail `37.849` bytes (`thumbs/549a3c0b4f6a4ada9cae45b3dcafee65.jpg`), mở được qua presigned GET (`HTTP 200`).
  5. Truy cập thẳng URL S3 không ký → bị từ chối `HTTP 403`.
  6. Gallery (`GET /images`) và Search (`GET /images?tag=ball`, `GET /images?tag=BALL`) trả cùng `1` kết quả; tag không tồn tại trả `0`.
  7. Tệp giả ảnh đổi đuôi `.jpg` (`imageId: 5dede50ac30f4ef882a5486ab7bb0965`) → Worker chặn ở bước magic bytes, ghi `status: ERROR` (`INVALID_IMAGE_FORMAT`), không gọi Rekognition và không tạo thumbnail.
  8. Tệp vượt quá 5 MiB (`6 MiB`) → S3 Presigned POST policy từ chối trực tiếp (`HTTP 400`).
  9. Truy vấn `aws dynamodb query` trên `PK = FEED#APPROVED` trả đúng item với 5 nhãn chuẩn hóa: `['ball', 'football', 'soccer', 'soccer ball', 'sport']`.
- **Đối chiếu CloudWatch Logs:**
  - Worker (`RequestId: 9af0c941-e361-4c63-88f1-6360ddbf1326`, thời gian chạy `2731.51 ms`, RAM tối đa `105 MB / 512 MB`): `DetectModerationLabels` (`requestId=9af5d591-f2a3-4817-ab65-d1de04b48336`, `count=0`), `DetectLabels` (`requestId=abc3f10f-a509-4d69-8294-b9c92ba6fa82`).
- **Kiểm thử giao diện Frontend trên trình duyệt Brave (HTTPS):** Upload `football.jpg` (`imageId: b104ffb063784c74901783f59463f1d1`) tự động chuyển sang `APPROVED`, hiển thị thumbnail, 5 chip tag và lọc gallery theo tag `ball` (`2` ảnh).

### 3.3. Bộ ảnh minh chứng (`docs/week-2-evidence/`)

| STT | Tệp minh chứng | Nội dung thể hiện |
| --- | --- | --- |
| 01 | [01_cloudshell_deploy.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-2-evidence/01_cloudshell_deploy.png) | Triển khai `deploy_week2.sh` thành công trên CloudShell (`7943-5149-0850`, `us-east-1`, `02:08:42 UTC+07`). |
| 02 | [02_apigateway_routes.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-2-evidence/02_apigateway_routes.png) | API Gateway HTTP API `isc-http-api-12161908` và 3 routes đã gắn Lambda integration. |
| 03 | [03_dynamodb_items.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-2-evidence/03_dynamodb_items.png) | Dữ liệu trong bảng DynamoDB `isc-images-12161908` (`IMAGE#`, `FEED#APPROVED`, `TAG#`). |
| 04 | [04_s3_objects_and_notification.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-2-evidence/04_s3_objects_and_notification.png) | Object trong `originals/`, `thumbs/` và cấu hình S3 Event Notification prefix `originals/`. |
| 05 | [05_cloudwatch_logs.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-2-evidence/05_cloudwatch_logs.png) | CloudWatch Logs của Lambda API & Worker kèm `imageId` và Rekognition `RequestId`. |
| 06 | [06_cloudshell_tests.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-2-evidence/06_cloudshell_tests.png) | Kết quả 9/9 ca kiểm thử `test_week2.sh` đạt. |
| 07 | [07_frontend_upload_and_search.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-2-evidence/07_frontend_upload_and_search.png) | Giao diện Frontend upload `APPROVED`, hiển thị thumbnail, tag và lọc theo tag `ball`. |
| 08 | [08_cleanup_verify.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-2-evidence/08_cleanup_verify.png) | Kết quả chạy `cleanup_week2.sh` lúc `02:29:21 UTC+07` xác nhận tài nguyên `isc-*` về 0. |
| 09 | [09_learner_lab_budget.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-2-evidence/09_learner_lab_budget.png) | Trạng thái Learner Lab cuối buổi (`Used $0 of $50`). |

---

## 4. Dọn tài nguyên, bảo mật và chi phí

- **Dọn tài nguyên:** Cuối phiên kiểm thử, `scripts/cleanup_week2.sh` đã xóa API Gateway, 2 Lambda, 2 CloudWatch Log Group, bảng DynamoDB và xóa toàn bộ object versions + delete markers trên 2 S3 bucket trước khi xóa bucket. Kiểm tra lại tại `02:29:21 UTC+07` xác nhận không còn tài nguyên `isc-*`.
- **Bảo mật:** Mã upload demo chỉ lưu tạm trong `scripts/deploy_state.env` (được chặn trong `.gitignore`) và `sessionStorage` trên trình duyệt. Toàn bộ mã nguồn, commit, log và ảnh nộp đều không chứa credential, `aws_session_token`, mã demo hay presigned URL còn hiệu lực.
- **Chi phí:** Learner Lab hiển thị `Used $0 of $50` sau khi dọn tài nguyên.

---

## 5. Khai báo sử dụng AI

| Hạng mục | Khai báo trung thực |
| --- | --- |
| **Công cụ AI** | Google Antigravity (mô hình Gemini) |
| **Phạm vi AI hỗ trợ** | Hỗ trợ viết mã nguồn Lambda API, Lambda Worker, Frontend, bộ 15 unit test cục bộ và 3 script Bash cho AWS CloudShell; hỗ trợ thao tác triển khai, chạy kiểm thử và chụp minh chứng trên trình duyệt Brave qua Chrome DevTools MCP; hỗ trợ biên tập báo cáo Tuần 2 và cập nhật tài liệu ôn tập vấn đáp. |
| **Prompt tổng hợp** | *"Triển khai Tuần 2 cho đồ án AWS Image Sharing Capstone theo `docs/kien-truc.md` và `docs/api.md`: viết Lambda API, Lambda Worker (Pillow + Rekognition), Frontend, unit test cục bộ, bộ script CloudShell (deploy/test/cleanup dùng LabRole và gắn tag), triển khai và kiểm thử thật trên AWS Learner Lab `us-east-1`, thu thập minh chứng và xuất báo cáo."* |
| **Phần sinh viên tự kiểm tra & chỉnh sửa** | Sinh viên kiểm tra toàn bộ logic code, xác nhận dùng execution role `LabRole` (không tạo IAM role/user mới), tách mã upload demo ra khỏi mã nguồn và `.gitignore`, kiểm tra URL ảnh `football.jpg` trên Wikimedia Commons theo giấy phép CC BY-SA 3.0, sử dụng endpoint HTTPS của S3 Frontend để tránh trình duyệt chặn HTTP, trực tiếp rà soát 9/9 ca test, 9 ảnh minh chứng và xác nhận dọn sạch tài nguyên cuối buổi. |

---

## 6. Kết luận và kế hoạch Tuần 3

- **Kết luận Tuần 2:** Hệ thống đã hoạt động thông suốt từ Frontend → API Gateway HTTP API → Lambda API → S3 Presigned POST → S3 Trigger → Lambda Worker (Pillow + Rekognition) → DynamoDB → Presigned GET. Cả hai thành viên đều hoàn thành 9 giờ làm việc thực tế đúng tiến độ.
- **Kế hoạch Tuần 3:**
  - Tăng cường bảo mật và kiểm thử ca biên (chặn CORS chặt theo origin frontend, kiểm thử ảnh bị kiểm duyệt `REJECTED`, kiểm thử chống trùng sự kiện khi S3 gửi lặp).
  - Bổ sung giám sát CloudWatch (API Gateway access log, CloudWatch Metric/Alarms cho `Errors` và `Throttles` của 2 Lambda).
  - Hoàn thiện tự động hóa dựng/dọn môi trường sạch một lệnh để sẵn sàng cho Tuần 4 tổng kết và quay video demo ≤ 10 phút.

---

## 7. Danh mục minh chứng trên GitHub

- Repository chính: https://github.com/PeterWeeee/image-sharing-capstone
- Báo cáo Tuần 2: https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/bao-cao-tuan-2.md
- Mã nguồn Lambda & Unit Tests: https://github.com/PeterWeeee/image-sharing-capstone/tree/main/lambda · https://github.com/PeterWeeee/image-sharing-capstone/tree/main/tests
- Giao diện Frontend: https://github.com/PeterWeeee/image-sharing-capstone/tree/main/frontend
- Bộ script CloudShell: https://github.com/PeterWeeee/image-sharing-capstone/tree/main/scripts
- Thư mục ảnh minh chứng Tuần 2: https://github.com/PeterWeeee/image-sharing-capstone/tree/main/docs/week-2-evidence

# Kiến trúc hệ thống — AWS Image Sharing Capstone (Phiên bản cuối kỳ)

> **Tệp sơ đồ chuẩn AWS (độ phân giải cao & in ấn):**
> - PNG: [architecture-diagram.png](architecture/architecture-diagram.png)
> - PDF: [architecture-diagram.pdf](architecture/architecture-diagram.pdf)
> - Nguồn chỉnh sửa draw.io: [architecture-diagram.drawio](architecture/architecture-diagram.drawio)

## 1. Sơ đồ kiến trúc tổng thể

```mermaid
flowchart TB
    User["Người dùng / Trình duyệt (HTTPS)"]
    WebBucket["Amazon S3 — Frontend Static Website\n(HTML/CSS/JS, Public Read-Only)"]
    APIGW["Amazon API Gateway HTTP API v2\n(Strict CORS · Throttling Rate=5/s, Burst=10)"]
    LambdaAPI["AWS Lambda — API Handler\n(Python 3.13 · 256 MB · 15s · LabRole)"]
    SSM["AWS SSM Parameter Store\n(SecureString Upload Code · Fallback Env)"]
    DDB["Amazon DynamoDB — Single-Table\n(PK/SK · PAY_PER_REQUEST · Query/TransactWrite)"]
    MediaBucket["Amazon S3 — Media Private Bucket\n(Block Public Access · Versioning · SSE-S3 AES256)"]
    LambdaWorker["AWS Lambda — Image Worker\n(Python 3.13 · 512 MB · 60s · Pillow · LabRole)"]
    Rek["Amazon Rekognition\n(DetectModerationLabels ≥70% → DetectLabels ≥75%)"]
    CW["Amazon CloudWatch\n(JSON Logs 14d · 4 Alarms · 1 Dashboard)"]

    User -->|"1. Tải giao diện tĩnh"| WebBucket
    User -->|"2. POST /uploads, GET /images, GET /images/{id}"| APIGW
    APIGW -->|"3. AWS_PROXY"| LambdaAPI
    LambdaAPI -->|"4a. Đọc mã demo (cache)"| SSM
    LambdaAPI -->|"4b. Put PENDING / Query Feed & Tag"| DDB
    LambdaAPI -->|"4c. Ký Presigned POST & Presigned GET (VersionId)"| MediaBucket
    User -->|"5. Upload trực tiếp originals/ & xem ảnh đã duyệt"| MediaBucket
    MediaBucket -->|"6. S3 Event Notification (prefix: originals/)"| LambdaWorker
    LambdaWorker -->|"7. Đọc ảnh gốc, kiểm magic bytes & ghi thumbs/"| MediaBucket
    LambdaWorker -->|"8. Kiểm duyệt trước → Gắn nhãn tối đa 8 tag"| Rek
    LambdaWorker -->|"9. TransactWriteItems (META + FEED + TAG#)"| DDB
    APIGW -.->|"Metrics & Access Logs"| CW
    LambdaAPI -.->|"JSON Logs, Errors & Throttles Alarms"| CW
    LambdaWorker -.->|"JSON Logs, Errors & Throttles Alarms"| CW
```

## 2. Đối chiếu dịch vụ & ràng buộc AWS Academy Learner Lab

| Dịch vụ AWS | Vai trò trong hệ thống | Lý do lựa chọn & Ràng buộc Learner Lab |
| :--- | :--- | :--- |
| **Amazon S3 (Frontend)** | Lưu trữ và phục vụ HTML/CSS/JS tĩnh | Không cần máy chủ web EC2, chi phí lưu trữ gần như `$0`, tách biệt hoàn toàn khỏi bucket ảnh riêng tư. |
| **Amazon API Gateway (HTTP API v2)** | Cổng HTTPS cho 3 route (`/uploads`, `/images`, `/images/{id}`), CORS chặt theo origin, Throttling | Rẻ hơn ~70% so với REST API, hỗ trợ CORS gốc và Throttling **`Rate=5/s, Burst=10`** nhằm giữ tải nằm trong giới hạn **`Lambda ≤ 10 concurrent executions`** của Learner Lab. |
| **AWS Lambda (API & Worker)** | Xử lý API (256 MB, 15s) và xử lý ảnh bất đồng bộ với `Pillow` (512 MB, 60s) | Kiến trúc 100% serverless (**0 EC2, 0 EBS**), trả phí theo millisecond, chạy trên execution role **`LabRole`** có sẵn (không tạo IAM role/user/group mới). |
| **AWS SSM Parameter Store** | Lưu trữ bảo mật mã demo upload (`SecureString`) | Tách bí mật khỏi mã nguồn và Git; Lambda API đọc kèm cache in-memory và có cơ chế fallback an toàn về biến môi trường `NoEcho` nếu Learner Lab hạn chế quyền SSM/KMS. |
| **Amazon S3 (Media Private)** | Lưu ảnh gốc (`originals/`) và thumbnail (`thumbs/`), kích hoạt sự kiện Worker | Bật **Block all public access**, **Versioning** (khóa `VersionId` đúng bản đã duyệt) và mã hóa **SSE-S3 (`AES256`)**; S3 Trigger chỉ lọc `originals/` để tránh vòng lặp vô hạn khi ghi `thumbs/`. |
| **Amazon Rekognition** | Kiểm duyệt nội dung (`DetectModerationLabels`) và nhận diện đối tượng (`DetectLabels`) | Dịch vụ AI quản lý sẵn, gọi kiểm duyệt trước (ngưỡng ≥ 70%); nếu vi phạm chuyển `REJECTED` ngay để tiết kiệm chi phí không gọi `DetectLabels` và không tạo thumbnail. |
| **Amazon DynamoDB** | Lưu metadata ảnh, danh sách gallery và chỉ mục tìm kiếm theo tag | Mô hình single-table `PK`/`SK`, chế độ **`PAY_PER_REQUEST`** (không tốn phí nhàn rỗi), truy vấn hoàn toàn bằng `Query` (không `Scan`), ghi nguyên tử bằng `TransactWriteItems`. |
| **Amazon CloudWatch** | Giám sát Logs (JSON có `imageId`/`requestId`), 4 Alarms (`Errors`/`Throttles`) và Dashboard | Đặt log retention **14 ngày** để tối ưu chi phí; theo dõi chủ động lỗi, throttling, độ trễ và lượng lời gọi của cả API Gateway và 2 hàm Lambda. |
| **AWS CloudFormation** | Khai báo hạ tầng dưới dạng mã (`infra/template.yaml`) | Đảm bảo tái tạo 100% hạ tầng chỉ với 1 lệnh triển khai, gắn nhất quán tag `Project=ImageSharingCapstone` & `Owner=24110200-24110330` và dọn sạch sau mỗi phiên. |

# Báo cáo tuần 1 — AWS Image Sharing Capstone

**Nhóm:** Nguyễn Tất Đô (24110200) và Nguyễn Trí Thái (24110330).

## Mục tiêu

Phác thảo kiến trúc chia sẻ ảnh, xác minh truy cập S3 qua presigned GET và thử Lambda với LabRole gọi Amazon Rekognition trong AWS Learner Lab. Thu thập bằng chứng từ AWS Console và CloudWatch.

## Thiết kế

- Bucket S3 riêng tư cho ảnh, bật versioning. Bucket riêng cho tệp frontend.
- API Gateway và Lambda quản lý upload, trạng thái và tìm kiếm. Ảnh đi trực tiếp qua presigned POST tới S3.
- Lambda xử lý sự kiện ảnh gọi Rekognition. Ảnh đạt kiểm duyệt được gắn nhãn, tạo thumbnail và công bố qua gallery.
- DynamoDB lưu metadata và các khóa tìm theo tag. Xem [sơ đồ kiến trúc](kien-truc.md) và [hợp đồng API](api.md).

## Kết quả và bằng chứng

| Hạng mục | Trạng thái |
| --- | --- |
| Repo GitHub riêng tư | Đã tạo `PeterWeeee/image-sharing-capstone`. GitHub đang chờ `Blayy23` chấp nhận lời mời cộng tác. |
| Mã Lambda tuần 1, test event, trang HTML | Đã chuẩn bị cục bộ. |
| S3 riêng tư, tags `Project`/`Owner`, presigned GET | Đã tạo bucket riêng tư `imgshare-media-w1-f37b6ca1` trong `us-east-1` và tải `originals/football.jpg` lúc 17:06:01 (UTC+07). URL trực tiếp trả `AccessDenied`. Presigned GET 5 phút mở được ảnh trong Brave. |
| Lambda và LabRole | Đã tạo `imgshare-week1-check-f37b6ca1` với Python 3.13 và LabRole. Invocation mặc định trả 200 lúc 16:56:09 ngày 10/12/2026 (UTC+07). Request ID `91593a89-daca-4813-8914-25aa8394892e`. |
| DetectLabels | Chạy thành công lúc 17:09:27 ngày 10/12/2026 (UTC+07). Nhãn gồm `Ball` và `Football`, cùng độ tin cậy 100%. Request ID `93383253-78f7-4e9d-b3c4-34957a93a2a8`. |
| DetectModerationLabels | Chạy thành công lúc 17:10:27 (UTC+07). Ảnh thử trả danh sách rỗng ở ngưỡng 70%. Request ID `8799137c-5451-4702-97e8-2d67eeb9cbb9`. |
| CloudWatch | Đã khớp Request ID của cả hai lần chạy Rekognition với log `rekognition_check` trong `/aws/lambda/imgshare-week1-check-f37b6ca1`. Hai log được ghi lúc 17:09:32.363 và 17:10:31.319 (UTC+07). |
| Ảnh chụp có Account ID, Region và thời gian | Thư mục `evidence_tuan_1/` cạnh repo có ảnh thử Lambda, thuộc tính S3, hai kết quả Rekognition và ảnh CloudWatch `05_cloudwatch_rekognition.png`. |
| Frontend S3 | Đã tải `frontend/index.html` lên `s3://imgshare-web-w1-f37b6ca1/index.html` trong `us-east-1` lúc 17:41:13 ngày 10/12/2026 (UTC+07). S3 lưu `Content-Type: text/html`. Presigned GET 5 phút hiển thị tiêu đề và nội dung trang trong Brave. URL trực tiếp trả `AccessDenied`. |
| Chi phí và dọn tài nguyên | Learner Lab hiển thị `Used $0 of $50` lúc kiểm tra khoảng 17:34 ngày 10/12/2026 (UTC+07). Hai bucket S3, Lambda và log group thử đang chờ dọn. Tổng chi phí và video tối đa 10 phút thuộc bàn giao cuối đợt. |

## Worklog

| Sinh viên | MSSV | Vai trò dự kiến | Số giờ thực tế |
| --- | --- | --- | --- |
| Nguyễn Tất Đô | 24110200 | Hạ tầng AWS, API upload, xử lý ảnh | Chờ thành viên xác nhận |
| Nguyễn Trí Thái | 24110330 | Frontend, DynamoDB, kiểm thử | Chờ thành viên xác nhận |

## AI hỗ trợ

ChatGPT hỗ trợ đề xuất kiến trúc, soạn mã Lambda thử, viết test event và tài liệu. Kết quả AWS chỉ được ghi vào báo cáo sau khi thực thi trong Learner Lab. Hai thành viên cần giải thích được quyền LabRole, cơ chế presigned URL, phiên bản object và hai tác vụ Rekognition.

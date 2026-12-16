# AWS Image Sharing Capstone

Ứng dụng chia sẻ ảnh trên AWS Academy Learner Lab có chức năng kiểm duyệt, nhận diện đối tượng và tìm ảnh theo nhãn.

## Hồ sơ tuần 2

| Tài liệu | Nội dung |
| --- | --- |
| [Báo cáo tiến độ tuần 2](docs/bao-cao-tuan-2.md) | Kết quả triển khai thật trên Learner Lab (`us-east-1`, `LabRole`), worklog 50/50 và khai báo AI. |
| [Minh chứng Tuần 2](docs/week-2-evidence) | 9 ảnh chụp CloudShell, API Gateway, DynamoDB, S3 Trigger, CloudWatch Logs, Frontend và xác nhận dọn tài nguyên. |
| [Lambda API & Worker](lambda/) | `common.py`, `api_handler.py` (Presigned POST/GET, DynamoDB Query) và `worker_handler.py` (Pillow, Rekognition, TransactWriteItems). |
| [Frontend](frontend/) | Giao diện web tĩnh (`index.html`, `styles.css`, `app.js`) upload trực tiếp lên S3 và tìm kiếm theo tag. |
| [Script CloudShell](scripts/) & [Unit Tests](tests/) | `deploy_week2.sh`, `test_week2.sh`, `cleanup_week2.sh` và 15 unit test cục bộ. |

## Hồ sơ tuần 1

| Tài liệu | Nội dung |
| --- | --- |
| [Báo cáo tiến độ](docs/bao-cao-tuan-1.md) | Kết quả theo yêu cầu tuần 1, cấu hình nền tảng, worklog và khai báo AI. |
| [Sơ đồ kiến trúc](docs/kien-truc.md) và [hợp đồng API](docs/api.md) | Luồng dữ liệu, điểm tích hợp và khóa DynamoDB dự kiến. |
| [Minh chứng Learner Lab](docs/week-1-evidence) | Ảnh Console, kết quả Lambda/Rekognition, log CloudWatch và xác nhận dọn tài nguyên. |
| [Mã Lambda](lambda/lambda_function.py), [sự kiện kiểm thử](lambda/events/) và [trang HTML](frontend/index.html) | Mã dùng để kiểm tra S3, Lambda và Rekognition trong tuần 1. |
| [Nguồn ảnh thử](docs/nguon-anh.md) | Tác giả, nguồn và giấy phép của ảnh dùng trong lab. |

## Phạm vi triển khai

Phiên thử ngày 10/12/2026 chạy trong `us-east-1`. Hai sự kiện Lambda kiểm tra `DetectLabels` và `DetectModerationLabels` trên ảnh S3. Hàm nhận `operation`, `bucket`, `key` và `versionId` tùy chọn. Khi dựng môi trường thử, thay bucket và key trong tệp JSON bằng bucket và khóa đối tượng của phiên lab hiện tại, rồi dùng execution role `LabRole` có sẵn.

API Gateway, DynamoDB và trigger S3 được mô tả trong thiết kế tuần 1. Các tài nguyên thử đã được dọn sau khi thu thập minh chứng.

# AWS Image Sharing Capstone

Ứng dụng chia sẻ ảnh trên AWS Academy Learner Lab có chức năng kiểm duyệt, nhận diện đối tượng và tìm ảnh theo nhãn.

## Hồ sơ tuần 3 (Tích hợp, Bảo mật, CloudWatch & IaC)

| Tài liệu | Nội dung |
| --- | --- |
| [Báo cáo tiến độ tuần 3](docs/bao-cao-tuan-3.md) | Kết quả triển khai CloudFormation `isc-stack-12221628`, 23/23 unit test, 10/10 ca kiểm thử bảo mật/tích hợp, CloudWatch Alarms/Dashboard, bảng 10 commit luân phiên (`9h + 9h`) và khai báo AI. |
| [Minh chứng Tuần 3](docs/week-3-evidence) | 9 ảnh chụp: output 23 unit test, deploy CloudFormation, 10 ca bảo mật, Frontend E2E, 4 CloudWatch Alarms, CloudWatch Dashboard, structured logs, cleanup về `0` và số dư `$0/50`. |
| [CloudFormation IaC (`infra/template.yaml`)](infra/template.yaml) | Dựng toàn bộ stack serverless dùng sẵn `LabRole` (không tạo IAM role/user mới), tag `Project`/`Owner`, CORS chặt theo origin, API throttling, CloudWatch Log Groups, **4 CloudWatch Alarms** (`Errors`/`Throttles` cho 2 Lambda) và **1 CloudWatch Dashboard**. |
| [Script Automation Tuần 3](scripts/) | `deploy_week3.sh` (tự động đóng gói `Pillow` + validate/deploy CloudFormation kèm fallback CLI), `test_week3.sh` (10 nhóm ca kiểm thử bảo mật, chống trùng, hết hạn presigned POST, CloudWatch) và `cleanup_week3.sh` (dọn sạch S3 versions, stack, alarms, dashboard và log groups). |
| [Lambda API & Worker (nâng cấp Tuần 3)](lambda/) | Siết CORS chặt theo `ALLOWED_ORIGINS`, security headers, structured JSON logging có `imageId`/`requestId`, retry an toàn cho lỗi tạm thời (`PROCESSING_ERROR`), khóa chống trùng sự kiện cho `APPROVED`/`REJECTED`. |
| [Frontend (nâng cấp Tuần 3)](frontend/) | Tích hợp end-to-end, hiển thị rõ trạng thái `APPROVED` / `REJECTED` (kèm nhãn kiểm duyệt, không cấp URL) / `ERROR`, tra cứu trạng thái theo `imageId` và lọc tag không phân biệt hoa thường. |
| [Unit Tests mở rộng (`tests/`)](tests/) | **23 unit test** (`python -m unittest discover -s tests -v`), bao phủ cả 15 ca Tuần 2 và 8 ca mới (CORS chặt, retry lỗi tạm thời, không retry lỗi vĩnh viễn, chống trùng sau `REJECTED`, `VersionId`). |

### Triển khai, kiểm thử và dọn dẹp nhanh trên AWS CloudShell (`us-east-1`)

```bash
bash scripts/deploy_week3.sh
bash scripts/test_week3.sh
bash scripts/cleanup_week3.sh
```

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

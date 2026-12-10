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
| S3 riêng tư, tags `Project`/`Owner`, presigned GET | Chờ xác minh trên AWS Learner Lab. |
| Lambda, LabRole và CloudWatch | Chờ xác minh trên AWS Learner Lab. |
| DetectLabels và DetectModerationLabels | Chờ chạy hai event trên AWS Learner Lab. |
| Ảnh chụp có Account ID, Region và thời gian | Chờ phiên AWS. |
| Chi phí và dọn tài nguyên | Cập nhật theo phiên AWS đã xác minh. Tổng chi phí và video tối đa 10 phút thuộc bàn giao cuối đợt. |

## Worklog

| Sinh viên | MSSV | Vai trò dự kiến | Số giờ thực tế |
| --- | --- | --- | --- |
| Nguyễn Tất Đô | 24110200 | Hạ tầng AWS, API upload, xử lý ảnh | Chờ thành viên xác nhận |
| Nguyễn Trí Thái | 24110330 | Frontend, DynamoDB, kiểm thử | Chờ thành viên xác nhận |

## AI hỗ trợ

ChatGPT hỗ trợ đề xuất kiến trúc, soạn mã Lambda thử, viết test event và tài liệu. Kết quả AWS chỉ được ghi vào báo cáo sau khi thực thi trong Learner Lab. Hai thành viên cần giải thích được quyền LabRole, cơ chế presigned URL, phiên bản object và hai tác vụ Rekognition.

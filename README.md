# AWS Image Sharing Capstone

Ứng dụng chia sẻ ảnh có gắn nhãn và kiểm duyệt tự động. Tuần 1 tập trung vào thử nghiệm S3, Lambda, Rekognition, CloudWatch và chốt thiết kế cho tuần 2.

- [Báo cáo tuần 1](docs/bao-cao-tuan-1.md)
- [Kiến trúc](docs/kien-truc.md)
- [Hợp đồng API](docs/api.md)
- [Nguồn ảnh thử](docs/nguon-anh.md)
- [Lambda kiểm tra Rekognition](lambda/lambda_function.py)
- [Trang HTML kiểm tra S3](frontend/index.html)

Lambda thử nhận `operation`, `bucket`, `key` và `versionId` tùy chọn. Chạy hai event trong `lambda/events/` với bucket/key thực của lab.

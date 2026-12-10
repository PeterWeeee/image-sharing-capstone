# Kiến trúc đề xuất

```mermaid
flowchart TB
    Web["Trình duyệt"]
    Site["Frontend lưu trên S3"]
    API["API Gateway HTTP API"]
    Handler["Lambda API"]
    Media["S3 ảnh riêng tư"]
    Worker["Lambda xử lý ảnh"]
    Vision["Amazon Rekognition"]
    DB["DynamoDB"]
    Logs["CloudWatch"]

    Site -->|Phục vụ tệp web| Web
    Web -->|Xin URL, xem trạng thái, tìm tag| API
    API --> Handler
    Handler -->|Metadata và truy vấn| DB
    Handler -->|Ký upload và đọc ảnh| Media
    Web -->|Upload và đọc qua URL ký sẵn| Media
    Media -->|Sự kiện tạo ảnh gốc| Worker
    Worker -->|Kiểm duyệt và gắn nhãn| Vision
    Worker -->|Ghi thumbnail| Media
    Worker -->|Cập nhật trạng thái và tag| DB
    Handler --> Logs
    Worker --> Logs
```

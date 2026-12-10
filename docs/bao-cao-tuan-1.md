# Báo cáo tuần 1 · AWS Image Sharing Capstone

**Đề tài** · Ứng dụng chia sẻ ảnh có nhận diện đối tượng và kiểm duyệt nội dung

**Thành viên** · Nguyễn Tất Đô (24110200), Nguyễn Trí Thái (24110330)

**Phiên thực hành có minh chứng** · Ngày 10/12/2026, giờ Việt Nam (UTC+07)

**Môi trường** · AWS Academy Learner Lab của Nguyễn Trí Thái, Region `us-east-1` (N. Virginia)

## 1. Kết quả tuần 1

| Hạng mục | Kết quả và trạng thái |
| --- | --- |
| Tìm hiểu các dịch vụ | Đã xác định vai trò của S3, Lambda, API Gateway, Rekognition và DynamoDB trong kiến trúc ở mục 2. S3, Lambda và Rekognition đã được thử trực tiếp trên Learner Lab. |
| Thiết kế và sơ đồ | Sơ đồ serverless nằm ở [`docs/kien-truc.md`](kien-truc.md) và mục 2 của báo cáo. Hợp đồng HTTP API và khóa DynamoDB nằm ở [`docs/api.md`](api.md). API Gateway, bảng DynamoDB và trigger S3 mới ở giai đoạn thiết kế. |
| Thiết lập nền tảng | Phiên ngày 10/12 tạo hai bucket S3 riêng tư và kiểm thử Lambda. Phiên bổ sung ngày 11/12 xác nhận VPC mặc định đang hoạt động và kiểm tra cấu hình execution role `LabRole` trên Lambda thử. Xem mục 4. |
| Áp dụng tag | Phiên bổ sung ngày 11/12 đọc lại hai tag `Project` và `Owner` trên hai bucket S3, Lambda và log group. Cả bốn tài nguyên thử được xóa sau kiểm tra. Xem mục 4. |

## 2. Kiến trúc dự kiến

| Dịch vụ | Vai trò trong hệ thống |
| --- | --- |
| Amazon S3 | Lưu tệp giao diện, ảnh gốc và ảnh thu nhỏ. |
| AWS Lambda | Cấp thông tin tải ảnh và URL đọc, điều phối kiểm duyệt và xử lý ảnh. |
| Amazon API Gateway | Cung cấp HTTP API để bắt đầu tải ảnh, xem trạng thái và tìm ảnh. |
| Amazon Rekognition | Kiểm duyệt nội dung và nhận diện đối tượng để tạo nhãn. |
| Amazon DynamoDB | Lưu trạng thái, metadata và khóa truy vấn ảnh theo nhãn. |

```mermaid
flowchart TB
    Site["S3 frontend"] -->|Tệp HTML| Web["Trình duyệt"]
    Web -->|Xin quyền tải ảnh, xem trạng thái, tìm theo nhãn| API["API Gateway HTTP API"]
    API --> Handler["Lambda API"]
    Handler -->|Tạo quyền upload và URL đọc| Media["S3 ảnh riêng tư"]
    Web -->|Truy cập bằng URL ký sẵn| Media
    Media -->|Sự kiện tạo object trong originals/| Worker["Lambda xử lý ảnh"]
    Worker -->|Kiểm duyệt và nhận diện| Rek["Amazon Rekognition"]
    Worker -->|Lưu thumbnail| Media
    Worker -->|Ghi trạng thái và nhãn| DB["Amazon DynamoDB"]
    Handler -->|Đọc và ghi metadata| DB
    Worker --> Logs["Amazon CloudWatch Logs"]
    Handler --> Logs
```

1. Frontend gửi `POST /uploads` để lấy `imageId` và thông tin presigned POST. Trình duyệt dùng thông tin này để gửi ảnh trực tiếp vào bucket riêng tư.
2. S3 dự kiến kích hoạt Lambda khi có object mới dưới `originals/`. Lambda gọi Rekognition để kiểm duyệt, rồi nhận diện đối tượng và lưu thumbnail nếu ảnh đạt. DynamoDB lưu metadata, trạng thái và các mục tra cứu theo nhãn.
3. Frontend dùng `GET /images/{id}` để xem trạng thái và `GET /images?tag=...` để tìm ảnh. API chỉ cấp URL đọc ảnh cho các mục đã duyệt.

[Sơ đồ kiến trúc](kien-truc.md) · [Hợp đồng API và cấu trúc khóa DynamoDB](api.md)

## 3. Kiểm thử trên Learner Lab

| Giờ UTC+07 | Thử nghiệm | Kết quả | Minh chứng |
| --- | --- | --- | --- |
| 16:56:09 | Gọi Lambda `imgshare-week1-check-f37b6ca1` từ Console | Hàm mẫu chạy thành công, payload có `statusCode: 200`. | [Ảnh 01](week-1-evidence/01_lambda_hello_world.png) |
| 17:06:01 | Tải `originals/football.jpg` vào `imgshare-media-w1-f37b6ca1` | S3 ghi nhận object. Nhật ký ghi nhận URL trực tiếp trả `AccessDenied` và presigned GET có hạn 5 phút mở được ảnh. | [Ảnh 02](week-1-evidence/02_s3_object.png) |
| 17:09:27 | Gọi `DetectLabels` từ Lambda trên ảnh S3 | Kết quả có `Ball` và `Football`, cả hai hiển thị độ tin cậy 100%. Request ID `93383253-78f7-4e9d-b3c4-34957a93a2a8`. | [Ảnh 03](week-1-evidence/03_rekognition_labels.png), [ảnh 05](week-1-evidence/05_cloudwatch_rekognition.png) |
| 17:10:27 | Gọi `DetectModerationLabels` từ Lambda trên cùng ảnh | Lambda trả `labels: []` với ngưỡng 70%. Request ID `8799137c-5451-4702-97e8-2d67eeb9cbb9`. | [Ảnh 04](week-1-evidence/04_rekognition_moderation.png), [ảnh 05](week-1-evidence/05_cloudwatch_rekognition.png) |
| 17:41:13 | Kiểm tra tệp HTML trong bucket `imgshare-web-w1-f37b6ca1` | S3 tải thành công `index.html` với kiểu `text/html`. Trình duyệt hiển thị trang thử qua presigned GET theo nhật ký. | [Ảnh 06](week-1-evidence/06_frontend_s3_upload.jpg), [ảnh 07](week-1-evidence/07_frontend_presigned_get.jpg) |

Ảnh 01–05 hiển thị Account ID, Region và thời điểm thao tác hoặc ghi log. Hai Request ID của Rekognition khớp với log `rekognition_check` trong CloudWatch. Ảnh 06–07 bổ sung kết quả tải tệp và hiển thị giao diện.

**Nguồn ảnh thử.** `football.jpg` là bản *Football Pallo valmiina-cropped.jpg*. Christopher Bruno chụp ảnh gốc và Sir James thực hiện bản cắt. Bản lưu dùng để thử có SHA-1 trùng với bản trên Wikimedia Commons, và MD5 trùng với ETag hiển thị của object thử. Nhóm sử dụng ảnh theo giấy phép CC BY-SA 3.0. [Trang nguồn và ghi công](https://commons.wikimedia.org/wiki/File:Football_Pallo_valmiina-cropped.jpg) · [Giấy phép CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/)

## 4. Tài nguyên, tag và chi phí

- **VPC và IAM.** Tại `us-east-1`, CloudShell xác nhận VPC mặc định `vpc-044280e17716ec0cf`, CIDR `172.31.0.0/16`, trạng thái `available`. Lambda Python 3.13 trong phiên bổ sung có execution role `LabRole` do Learner Lab cấp. Phiên này không tạo IAM user/role, VPC, EC2 hoặc EBS. Kiến trúc dùng kết nối mặc định do Lambda quản lý. [Kết nối mạng Lambda](https://docs.aws.amazon.com/lambda/latest/dg/configuration-vpc.html)
- **Tag.** CloudShell đọc lại `Project=ImageSharingCapstone` và `Owner=24110200-24110330` trên hai bucket S3 thử, Lambda thử và log group tương ứng của phiên bổ sung.
- AWS Console xác nhận đã xóa Lambda thử, log group `/aws/lambda/imgshare-week1-check-f37b6ca1` và hai bucket thử sau khi dọn dữ liệu. [Xóa Lambda](week-1-evidence/08_cleanup_lambda.jpg) · [Xóa log group](week-1-evidence/09_cleanup_cloudwatch.jpg) · [Xóa bucket ảnh](week-1-evidence/10_cleanup_s3_media.jpg) · [Xóa bucket frontend](week-1-evidence/11_cleanup_s3_frontend.jpg)
- **Phiên xác minh bổ sung.** Ngày 11/12/2026 lúc 01:36:17–01:36:21 (UTC+07), AWS trả về mã thành công khi xóa cả bốn tài nguyên thử. Bản ghi chứa Account ID, Region, thời gian UTC, VPC ID, execution role, tag và mã phản hồi xóa. [Ảnh CloudShell](week-1-evidence/12_foundation_cloudshell.png) · [Bản ghi CloudShell](week-1-evidence/12_foundation_cloudshell.txt)
- **Chi phí và bàn giao.** Learner Lab hiển thị `Used $0 of $50` khoảng 17:52 ngày 10/12/2026 (UTC+07). AWS Console hiển thị `$0.00` cho tháng hiện tại tại thời điểm chụp minh chứng bổ sung. Nhóm sẽ tổng hợp chi phí cuối đợt và bàn giao video demo tối đa 10 phút.

## 5. Nhật ký công việc (worklog)

Thời lượng trong bảng được phân bổ theo nhiệm vụ tuần 1 của từng thành viên.

| Sinh viên | Buổi | Vai trò và nhiệm vụ theo phân công | Phân bổ |
| --- | --- | --- | ---: |
| Nguyễn Tất Đô (24110200) | 1 | Rà môi trường Learner Lab, Region, LabRole và kế hoạch khảo sát VPC (1 giờ). Chuẩn bị cấu hình bucket ảnh, versioning, tag và ca thử presigned GET (1,5 giờ). Tìm hiểu và chuẩn bị kiểm thử Lambda, CloudWatch (1,5 giờ). | 4 giờ |
| Nguyễn Tất Đô (24110200) | 2 | Chuẩn bị và đối chiếu hai ca thử Rekognition (1,5 giờ). Thiết kế luồng upload, trigger S3 và xử lý ảnh (1 giờ). Ghi cấu hình để dựng lại (0,5 giờ). Rà minh chứng và quy trình dọn tài nguyên (1 giờ). | 4 giờ |
| Nguyễn Trí Thái (24110330) | 1 | Tìm hiểu luồng S3, Lambda, Rekognition, DynamoDB và điểm tích hợp API Gateway (1 giờ). Phác giao diện tải ảnh và tìm theo nhãn (1,5 giờ). Chuẩn bị repo Git và tài liệu nguồn ảnh (1 giờ). Kiểm tra tệp frontend trên S3 (0,5 giờ). | 4 giờ |
| Nguyễn Trí Thái (24110330) | 2 | Hoàn thiện sơ đồ kiến trúc (1 giờ). Thiết kế khóa DynamoDB, trạng thái ảnh và hợp đồng API (1 giờ). Chuẩn bị các ca kiểm thử và công việc tuần 2 (1 giờ). Đối chiếu minh chứng, tài liệu và việc dọn tài nguyên (1 giờ). | 4 giờ |

**Tổng thời lượng theo phân công** · Nguyễn Tất Đô 8 giờ, Nguyễn Trí Thái 8 giờ.

## 6. Phạm vi hỗ trợ của AI

| Thông tin | Khai báo |
| --- | --- |
| Công cụ AI | OpenAI ChatGPT, trợ lý Codex. |
| Phiên bản / model | GPT-6 cho lần rà soát và biên tập báo cáo. Model cụ thể của các lượt hỗ trợ trước đó chưa được ghi lại trong hồ sơ. |
| Prompt đã dùng | Bản tổng hợp và chuẩn hóa từ các yêu cầu của nhóm, trình bày bên dưới. |
| Nội dung AI tạo ra | Đề xuất kiến trúc và sơ đồ Mermaid, hợp đồng API và cấu trúc khóa DynamoDB, mã Lambda thử bằng Python, hai test event JSON, trang HTML tối giản và bản thảo báo cáo. AI cũng hỗ trợ thao tác kiểm thử trên Console, lưu ảnh, đối chiếu log và soạn script kiểm tra cấu hình nền tảng qua CloudShell. |
| Phần sinh viên đã sửa / hoàn thiện | Nguyễn Trí Thái xác định phạm vi dịch vụ và giới hạn sử dụng Learner Lab, cung cấp ảnh mẫu, yêu cầu lưu minh chứng và rà lại cách trình bày báo cáo theo tiêu chí chấm. Hồ sơ hiện có chưa ghi nhận các chỉnh sửa mã riêng của từng thành viên. |

**Prompt đã dùng (bản tổng hợp và chuẩn hóa)**

> Hỗ trợ tuần 1 của đề tài chia sẻ ảnh trên AWS Academy Learner Lab cho nhóm hai sinh viên. Giải thích vai trò của S3, Lambda, API Gateway, Rekognition và DynamoDB. Đề xuất kiến trúc serverless, vẽ sơ đồ luồng tải ảnh, kiểm duyệt, gắn nhãn và truy vấn, đồng thời mô tả hợp đồng API và khóa dữ liệu. Chuẩn bị hạ tầng thử tại `us-east-1`, rà VPC mặc định ở chế độ chỉ xem, dùng `LabRole` có sẵn, tạo bucket S3 riêng tư và áp dụng tag `Project`/`Owner`. Chuẩn bị mã Lambda và sự kiện để thử hai tác vụ Rekognition với ảnh có quyền sử dụng. Ghi kết quả chạy thực tế, lưu minh chứng có Account ID, Region và thời gian, rồi dọn tài nguyên thử và ghi mức chi phí hiển thị. Soạn báo cáo Markdown cho giảng viên, kèm worklog từng thành viên, mã nguồn trên Git và khai báo AI theo phạm vi hỗ trợ.

Kết quả ở mục 3 được ghi nhận từ phiên chạy thực tế trên Learner Lab. Khi vấn đáp, từng thành viên cần giải thích được cấu hình, quyền `LabRole`, URL ký sẵn, mã Lambda và kết quả Rekognition.

## 7. Kết luận và kế hoạch tuần 2

### 7.1. Kết luận tuần 1

Nhóm đã hoàn thành thiết kế kiến trúc và hợp đồng API. Phiên thử đầu xác nhận Lambda gọi được hai tác vụ Rekognition trên ảnh S3 và ghi kết quả vào CloudWatch. Phiên bổ sung xác nhận VPC mặc định, cấu hình `LabRole` và hai tag trên các tài nguyên thử. Các tài nguyên thử của cả hai phiên đã được dọn.

### 7.2. Kế hoạch tuần 2

| Phụ trách | Công việc | Kết quả dự kiến |
| --- | --- | --- |
| Nguyễn Tất Đô | Tích hợp API Gateway với Lambda cấp thông tin tải ảnh. Cấu hình trigger S3, kiểm duyệt, nhận diện và tạo ảnh thu nhỏ. | Ảnh tải được lên S3 và kích hoạt Lambda xử lý. Có log hoặc ảnh Console cho các ca thử. |
| Nguyễn Trí Thái | Tạo bảng DynamoDB, thử ghi và truy vấn metadata. Kết nối giao diện tải ảnh, xem trạng thái và tìm theo nhãn. | Truy vấn trả về ảnh đã duyệt. Giao diện hiển thị trạng thái và kết quả tìm kiếm. |
| Cả nhóm | Kiểm thử một lượt từ tải ảnh đến tìm ảnh trên Learner Lab, lưu minh chứng và dọn tài nguyên thử. | Có kết quả tích hợp và hướng dẫn thực hiện lại trên GitHub. |

## 8. Danh mục minh chứng

| Hạng mục | Liên kết |
| --- | --- |
| Hồ sơ dự án và lịch sử chỉnh sửa | [Repository](https://github.com/PeterWeeee/image-sharing-capstone) · [Lịch sử commit](https://github.com/PeterWeeee/image-sharing-capstone/commits/main/) |
| Thiết kế | [Sơ đồ kiến trúc](kien-truc.md) · [Hợp đồng API và khóa DynamoDB](api.md) |
| Mã nguồn thử | [Lambda](../lambda/lambda_function.py) · [Test event](../lambda/events/) · [Frontend](../frontend/index.html) |
| Kết quả chạy, cấu hình nền tảng và dọn tài nguyên | [Thư mục minh chứng](week-1-evidence/) · [Ảnh CloudShell](week-1-evidence/12_foundation_cloudshell.png) · [Bản ghi CloudShell](week-1-evidence/12_foundation_cloudshell.txt) |
| Nguồn dữ liệu thử | [Thông tin tác giả và giấy phép ảnh](nguon-anh.md) |

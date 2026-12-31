# AWS Image Sharing Capstone (Project #666)

Ứng dụng chia sẻ ảnh serverless trên **AWS Academy Learner Lab** (`us-east-1`, `LabRole`) có kiểm duyệt nội dung, gắn nhãn đối tượng tự động bằng **Amazon Rekognition**, tạo thumbnail, thư viện ảnh và tìm kiếm theo tag.

- **Thành viên:** Nguyễn Tất Đô (`24110200` · GitHub `Blayy23`) & Nguyễn Trí Thái (`24110330` · GitHub `PeterWeeee`)
- **Sơ đồ kiến trúc cuối kỳ:** [docs/kien-truc.md](docs/kien-truc.md) · [architecture-diagram.png](docs/architecture/architecture-diagram.png) · [architecture-diagram.pdf](docs/architecture/architecture-diagram.pdf) · [architecture-diagram.drawio](docs/architecture/architecture-diagram.drawio)

---

## Triển khai, Kiểm thử & Dọn dẹp 1 lệnh trên AWS CloudShell (`us-east-1`)

### Điều kiện tiên quyết (AWS Academy Learner Lab)
- Mở **AWS Academy Learner Lab**, bật trạng thái **AWS xanh** và chọn Region **`us-east-1`**.
- Hệ thống sử dụng sẵn execution role **`LabRole`** (không tạo IAM user/group/role mới), **0 EC2**, **0 EBS**, API Gateway throttling **`Rate=5/s, Burst=10`** tuân thủ giới hạn **`Lambda ≤ 10 concurrent executions`**, và tự động gắn tag `Project=ImageSharingCapstone`, `Owner=24110200-24110330`.

### Chạy toàn bộ vòng đời (Tuần 4 — phiên bản hoàn thiện cuối kỳ)

```bash
# 1. Chạy toàn bộ 25 unit test cục bộ (không cần tài nguyên AWS)
python3 -m unittest discover -s tests -v

# 2. Triển khai toàn bộ stack CloudFormation + SSM Parameter Store + S3 Trigger + Frontend
bash scripts/deploy_week4.sh

# 3. Chạy kiểm thử tổng định lượng (Bảo mật, Latency Min/Avg/P95/Max, Tải 6 concurrent, CloudWatch)
bash scripts/test_week4_overall.sh

# 4. Dọn sạch 100% tài nguyên (S3 versions/delete markers, CloudFormation stack, SSM, Alarms, Dashboard, Logs)
bash scripts/cleanup_week4.sh
```

> **Lưu ý bảo mật:** File trạng thái `scripts/deploy_state.env` (chứa mã demo phiên tạm thời) được chặn hoàn toàn trong `.gitignore`, cấp quyền `chmod 600` và tự động xóa sạch sau khi chạy `cleanup_week4.sh`.

---

## Chỉ mục hồ sơ 4 tuần

### Tuần 4 — Kiểm thử tổng, Tối ưu chi phí, Dọn dẹp & Bàn giao cuối kỳ
| Tài liệu | Nội dung |
| --- | --- |
| [Báo cáo tiến độ tuần 4](docs/bao-cao-tuan-4.md) | Tổng kết kiểm thử định lượng (`isc-stack-12310927`), 25/25 unit test, Cost Explorer `$0.00`, lịch sử 8 commit rải đều khớp Worklog (`8h + 8h`, lũy kế `34h + 34h`) và khai báo AI chuẩn Appendix B. |
| [Phân tích Kiểm thử, Chi phí & Bài học](docs/tong-ket-ky-thuat-va-chi-phi.md) | Bảng latency 4 API (`42.7–48.7 ms`), test tải đồng thời 6 concurrent (`12/12 HTTP 200`), báo cáo Cost Explorer 10 dịch vụ, 6 giải pháp tối ưu chi phí và 7 sự cố thực tế đã xử lý. |
| [Minh chứng Tuần 4](docs/week-4-evidence/) | 8 ảnh chụp: 25 unit test, deploy CFN/SSM, kiểm thử latency/load, CloudWatch Dashboard & 4 Alarms, Cost Explorer Service & Tag, xác nhận cleanup về `0` và số dư `$0/50`. |
| [Sơ đồ kiến trúc chuẩn AWS](docs/architecture/) | Bản đồ 3 tầng độ phân giải cao `architecture-diagram.png`, `architecture-diagram.pdf`, nguồn `architecture-diagram.drawio` và tài liệu [docs/kien-truc.md](docs/kien-truc.md) khớp 100% deployment. |
| [CloudFormation IaC nâng cấp (`infra/template.yaml`)](infra/template.yaml) | Siết API Throttling `Rate=5/s, Burst=10` (khớp `Lambda ≤ 10 concurrency`), hỗ trợ đọc mã upload từ **AWS SSM Parameter Store (`SecureString`)** kèm fallback an toàn, 4 CloudWatch Alarms và Dashboard. |
| [Bộ Script Tuần 4 (`scripts/*_week4.sh`)](scripts/) | `deploy_week4.sh` (SSM + CloudFormation), `test_week4_overall.sh` (đo latency Min/Avg/P95/Max + tải nhẹ 6 concurrent + bảo mật) và `cleanup_week4.sh` (dọn sạch 100% kể cả SSM Parameter). |
| [25 Unit Tests (`tests/`)](tests/) | Bao phủ toàn bộ API, Worker, CORS chặt, retry/idempotency, `VersionId`, nhánh `REJECTED`/`ERROR`, SSM Parameter Store cache & fallback. |

### Tuần 3 — Tích hợp, Bảo mật, CloudWatch & IaC *(GVHD đã duyệt)*
| Tài liệu | Nội dung |
| --- | --- |
| [Báo cáo tiến độ tuần 3](docs/bao-cao-tuan-3.md) | Triển khai CloudFormation `isc-stack-12221628`, 23/23 unit test, 10/10 ca bảo mật/tích hợp, 4 CloudWatch Alarms & Dashboard, 10 commit luân phiên (`9h + 9h`). |
| [Minh chứng Tuần 3](docs/week-3-evidence) | 9 ảnh chụp: unit test, deploy CFN, 10 ca bảo mật, Frontend E2E, 4 Alarms, Dashboard, structured logs, cleanup về `0` và số dư `$0/50`. |

### Tuần 2 — Tính năng lõi *(GVHD đã duyệt)*
| Tài liệu | Nội dung |
| --- | --- |
| [Báo cáo tiến độ tuần 2](docs/bao-cao-tuan-2.md) | Triển khai DynamoDB single-table, Lambda API/Worker, API Gateway, Frontend S3, 15 unit test và 9/9 ca kiểm thử AWS (`9h + 9h`). |
| [Minh chứng Tuần 2](docs/week-2-evidence) | 9 ảnh chụp CloudShell, API Gateway, DynamoDB, S3 Trigger, CloudWatch Logs, Frontend, cleanup và số dư `$0/50`. |

### Tuần 1 — Nền tảng & Thiết kế *(GVHD đã duyệt)*
| Tài liệu | Nội dung |
| --- | --- |
| [Báo cáo tiến độ tuần 1](docs/bao-cao-tuan-1.md) | Thiết kế kiến trúc, [hợp đồng API](docs/api.md), [nguồn ảnh CC BY-SA 3.0](docs/nguon-anh.md), thử nghiệm `DetectLabels` & `DetectModerationLabels`. |
| [Minh chứng Tuần 1](docs/week-1-evidence) | 12 tệp ảnh chụp Console, Rekognition, CloudWatch và xác nhận dọn tài nguyên. |

# Báo cáo tiến độ Tuần 4 (Tuần cuối) · AWS Image Sharing Capstone (Project #666)

**Đề tài:** Ứng dụng chia sẻ ảnh có nhận diện đối tượng và kiểm duyệt nội dung (*Image sharing application with automatic object recognition*)  
**Môn học:** Điện toán đám mây (AWS Academy) — Năm học 2026–2027  
**Thành viên:** Nguyễn Tất Đô (MSSV `24110200`, GitHub `Blayy23`), Nguyễn Trí Thái (MSSV `24110330`, GitHub `PeterWeeee`)  
**Tổng số giờ làm việc thực tế Tuần 4:** Nguyễn Tất Đô: **8 giờ** · Nguyễn Trí Thái: **8 giờ** · Tổng cộng: **16 giờ** *(Lũy kế 4 tuần: 34 giờ/sinh viên, tổng 68 giờ ≥ 64 giờ quy định)*  
**Thời gian thực hiện:** 25/12/2026 – 31/12/2026 (phiên triển khai, kiểm thử định lượng, quay demo & cleanup thật trên AWS: **31/12/2026**, `16:25`–`19:07` UTC+07)  
**Môi trường:** AWS Academy Learner Lab, Account ID `7943-5149-0850`, Region `us-east-1` (N. Virginia), Execution Role `LabRole`  
**Repository GitHub:** https://github.com/PeterWeeee/image-sharing-capstone  
**Báo cáo Tuần 4:** `docs/bao-cao-tuan-4.md` · **Phân tích kiểm thử & chi phí:** `docs/tong-ket-ky-thuat-va-chi-phi.md`  
**Thư mục minh chứng Tuần 4:** `docs/week-4-evidence/` · **Sơ đồ kiến trúc cuối kỳ:** `docs/architecture/`

---

## 1. Mục tiêu Tuần 4, Kết quả đạt được & Phản hồi góp ý Tuần 3

Trong Tuần 4, nhóm hoàn tất trọn vẹn phạm vi *"Week 4: overall testing, cost optimization, resource cleanup, and writing the report and demo"*, đồng thời khắc phục triệt để 2 điểm giảng viên nhắc sau Tuần 3 và hoàn thiện đầy đủ gói nộp cuối kỳ **`P666_24110200_24110330`**:

| Yêu cầu Tuần 4 & Góp ý GVHD sau Tuần 3 | Kết quả thực hiện trong Tuần 4 | Minh chứng đối chiếu |
| :--- | :--- | :--- |
| **1. Commit từng hạng mục ngay khi xong, không gom cuối giờ** | Toàn bộ 8 commit Tuần 4 được đẩy rải đều theo đúng tiến trình từng chặng trong ngày `31/12/2026` (từ `16:03` đến `19:15 UTC+07`), luân phiên rõ ràng **4 commit Đô (`Blayy23`) / 4 commit Thái (`PeterWeeee`)**. | Bảng Mục 2.3 bên dưới |
| **2. Ngày Worklog khớp 100% timestamp commit GitHub** | Mọi dòng Worklog có gắn SHA commit đều ghi chính xác ngày **`31/12/2026`** kèm khung giờ đối chiếu 1-1 từ `git log --date=iso`; các buổi chuẩn bị/rà soát/ôn tập trước đó không gắn SHA của ngày 31/12. | Bảng Mục 2.2 & 2.3 |
| **3. Kiểm thử tổng định lượng & Ràng buộc Learner Lab (`Lambda ≤ 10 concurrency`)** | Hạ API throttling `Rate=5/s, Burst=10`; thêm hỗ trợ SSM Parameter Store (`SecureString` + fallback `NoEcho` đã kiểm chứng thực tế trên Lab); **25/25 unit test PASS (`0.082s`)** trên CloudShell; đo latency 4 API (`42.7–48.7 ms` avg) & test tải 6 concurrent × 2 đợt đạt **12/12 HTTP 200**, **4/4 CloudWatch Alarms `OK`**. | `01`, `02`, `03`, `04`, `docs/tong-ket-ky-thuat-va-chi-phi.md` |
| **4. Tối ưu chi phí, Cost Explorer & Cleanup cuối đợt** | Trích xuất **AWS Cost Explorer** thật tháng `12/2026` (10 dịch vụ, tổng **`$0.00`**), xác minh **15/15 tài nguyên sống** gắn tag `Project`/`Owner`, phân tích 6 giải pháp tối ưu chi phí và dọn sạch 100% tài nguyên về `0` lúc `19:07:00 UTC+07` (`Used $0 of $50`). | `05`, `06`, `07`, `08` |
| **5. Sơ đồ kiến trúc, Video Demo ≤ 10 phút, Final Report & Vấn đáp** | Xuất sơ đồ kiến trúc 3 tầng trực quan (`PNG`/`PDF`/`.drawio`), quay **Video Demo ≤ 10 phút** live trên AWS (cả Thái & Đô trình bày), hoàn thiện **Final Report (PDF/DOCX, 15–30 trang)** kèm Appendix A/B, gói nộp `P666_24110200_24110330` và cập nhật 2 bộ ôn tập vấn đáp. | `docs/architecture/`, `Final_Report_P666_24110200_24110330.pdf` |

---

## 2. Bảng tổng hợp phân công, Nhật ký công việc (Worklog) và Lịch sử Commit

### 2.1. Phân công nhiệm vụ Tuần 4 (50/50)

| Thành viên | MSSV | GitHub | Vai trò và nhiệm vụ chính trong Tuần 4 | Số giờ cá nhân | Họp / Quay demo / Ôn tập | Tổng số giờ |
| :--- | :---: | :---: | :--- | :---: | :---: | :---: |
| **Nguyễn Tất Đô** | `24110200` | `Blayy23` | Tinh chỉnh `infra/template.yaml` (throttling `Rate=5/s, Burst=10` khớp `Lambda ≤ 10 concurrency`, tham số SSM Parameter Store) & mở rộng 25 unit test; viết bộ 3 script `scripts/*_week4.sh`; triển khai `isc-stack-12310927`, chạy kiểm thử định lượng latency/load, chụp 8 ảnh minh chứng CloudWatch/Cost Explorer/Cleanup; viết phân tích kiểm thử, chi phí & bài học kinh nghiệm; đồng trình bày Video Demo và ôn tập vấn đáp. | 5,5 giờ | 2,5 giờ | **8 giờ** |
| **Nguyễn Trí Thái** | `24110330` | `PeterWeeee` | Rà soát Rubric & nhận xét Tuần 3, lập kế hoạch Tuần 4; đồng bộ `docs/kien-truc.md`, thiết kế & xuất sơ đồ kiến trúc 3 tầng (`PNG`/`PDF`/`.drawio`); cập nhật `README.md`; soạn kịch bản & trực tiếp quay + biên tập Video Demo ≤ 10 phút; biên soạn `docs/bao-cao-tuan-4.md`, **Final Report (15–30 trang, DOCX/PDF)** kèm Appendix A/B, đóng gói `P666_24110200_24110330` và ôn tập vấn đáp. | 5,5 giờ | 2,5 giờ | **8 giờ** |
| **Tổng cộng** | | | | **11 giờ** | **5 giờ** | **16 giờ** |

### 2.2. Nhật ký công việc (Worklog Tuần 4 — khớp chính xác ngày & giờ commit GitHub)

| Ngày (UTC+07) | Thành viên | Công việc thực hiện | Giờ | Dịch vụ / Tài nguyên AWS | Minh chứng (Commit / File) | Vấn đề & Cách xử lý |
| :---: | :--- | :--- | :---: | :--- | :--- | :--- |
| 29/12/2026 | Nguyễn Trí Thái | Đọc lại nhận xét GVHD Tuần 3, đối chiếu toàn bộ yêu cầu `Student_Project_Guide_and_Rubric.docx` (Mục 2.3, 4, 5, 6, 7), rà soát các điểm cần bổ sung cho Tuần 4 và họp nhóm thống nhất phân công. *(Không phát sinh commit)* | 1,5 | — | `KeHoach_Capstone_ImageSharing.md` | Phát hiện thiếu ghi nhận giới hạn `Lambda ≤ 10 concurrent executions` và cần bổ sung Cost Explorer + sơ đồ AWS PNG/PDF. |
| 29/12/2026 | Nguyễn Tất Đô | Rà soát lại toàn bộ cấu hình IaC `infra/template.yaml`, giới hạn Learner Lab cho Lambda & SSM Parameter Store, thiết kế kịch bản đo latency và kiểm thử tải nhẹ đồng thời trong ngưỡng an toàn; họp nhóm chốt kế hoạch Tuần 4. *(Không phát sinh commit)* | 1,5 | — | `KeHoach_Tuan4.md` | Xác định API Gateway burst 20 cao hơn ngưỡng 10 concurrency của Lab → lên phương án hạ xuống `Rate=5/s, Burst=10`. |
| 30/12/2026 | Nguyễn Trí Thái | Đọc rà soát toàn bộ mã nguồn `api_handler.py`, `frontend/app.js` và chuẩn bị dàn ý Final Report 9 mục chuẩn + phân chia nội dung kịch bản Demo Video cho 2 thành viên. *(Không phát sinh commit)* | 1,0 | — | Dàn ý Final Report & kịch bản demo | Sắp xếp trình tự demo 5 tab gọn trong 8 phút để không vượt trần 10 phút. |
| 30/12/2026 | Nguyễn Tất Đô | Rà soát lại `worker_handler.py`, `template.yaml`, danh sách lỗi đã gặp qua Tuần 1–3 để tổng hợp mục *Problems met & lessons learned* và chuẩn bị ôn tập vấn đáp chéo phần của Thái. *(Không phát sinh commit)* | 1,0 | — | Ghi chú kỹ thuật & ôn tập vấn đáp | Hệ thống hóa cấu trúc single-table DynamoDB và luồng CORS/presigned URL của nhánh API. |
| 31/12/2026 *(15:00–16:15)* | Nguyễn Tất Đô | Tinh chỉnh `infra/template.yaml` (`Rate=5/s, Burst=10`, tham số SSM Parameter Store), nâng cấp `lambda/api_handler.py` & mở rộng lên **25/25 unit test PASS** (`06d4907` lúc `16:03`); viết bộ 3 script `deploy_week4.sh`, `test_week4_overall.sh`, `cleanup_week4.sh` (`5aadaf2` lúc `16:08`). | 1,5 | CloudFormation, API Gateway, Lambda, SSM | Commit `06d4907`, `5aadaf2` | Chuẩn hóa line ending LF cho 3 script Bash để chạy ổn định trên Amazon Linux CloudShell. |
| 31/12/2026 *(15:00–18:05)* | Nguyễn Trí Thái | Đồng bộ `docs/kien-truc.md` và vẽ sơ đồ kiến trúc `PNG`/`PDF`/`.drawio` (`d2fe710` lúc `16:07`); cập nhật `README.md` (`5b1ebaf` lúc `16:12`); thiết kế lại sơ đồ kiến trúc thành bố cục 3 tầng Trái→Phải trực quan cho video demo (`bdaa8fe` lúc `17:53`) và chuẩn bị lời thoại demo. | 2,0 | — | Commit `d2fe710`, `5b1ebaf`, `bdaa8fe` | Sơ đồ bản đầu nhiều đường chéo khó nhìn khi thuyết trình → vẽ lại 3 tầng swimlane không cắt chéo. |
| 31/12/2026 *(16:20–19:10)* | Nguyễn Tất Đô | Vận hành phiên AWS Learner Lab (`us-east-1`): chạy lại 25/25 unit test trên CloudShell, triển khai `isc-stack-12310927`, chạy `test_week4_overall.sh` (đo latency + tải 6 concurrent), chụp CloudWatch Dashboard/Alarms, Cost Explorer (Service & Tag), phối hợp quay Video Demo (~40 phút gồm chuẩn bị/quay/edit), dọn sạch 100% tài nguyên về `0` (`Used $0/50`), đẩy 8 ảnh minh chứng (`b1a4859` lúc `19:07`) và viết phân tích kiểm thử & chi phí (`22306fe` lúc `19:08`). | 3,0 | CloudShell, CFN, S3, Lambda, API GW, DynamoDB, Rekognition, CloudWatch, Cost Explorer | Commit `b1a4859`, `22306fe`; `docs/week-4-evidence/01..08` | Cài `Pillow` trong virtualenv CloudShell (bỏ `--user`); xử lý fallback khi Learner Lab chặn `ssm:PutParameter`; làm mới phiên Console sau khi End Lab để xác minh cleanup về `0`. |
| 31/12/2026 *(17:45–20:15)* | Nguyễn Trí Thái | Phối hợp quay trực tiếp Video Demo live trên AWS (30 phút quay + 10 phút chuẩn bị & biên tập hậu kỳ), biên soạn `docs/bao-cao-tuan-4.md`, `group/BaoCao_Tuan4_Website.md`, xuất **Final Report PDF/DOCX (15–30 trang)** kèm Appendix A/B, đóng gói `P666_24110200_24110330` và cập nhật 2 tệp ôn tập vấn đáp. | 2,5 | S3 Frontend, API GW, DynamoDB | Commit báo cáo Tuần 4 (`31/12/2026`); `Final_Report_P666_24110200_24110330.pdf` | Đối chiếu chéo 100% timestamp `git log --date=iso` khớp bảng Worklog và rà đủ 12/12 Checklist Mục 7. |
| 31/12/2026 *(tối)* | Cả 2 thành viên | Tự đọc lại toàn bộ Final Report, rà soát mã nguồn của cả hai nhánh và diễn tập vấn đáp Authorship Check (Mục 6: mỗi người giải thích 5 hạng mục ngẫu nhiên không dùng AI/tài liệu). *(1 giờ/người)* | 2,0 *(1h/SV)* | — | `OnTap_VanDap_Thai_24110330.md`, `OnTap_VanDap_Do_24110200.md` | Đảm bảo cả hai thành viên giải thích thành thạo toàn hệ thống. |
| **Tổng cộng Tuần 4** | **Đô: 8,0 giờ · Thái: 8,0 giờ** | | **16,0** | | | **Lũy kế 4 tuần: 34h + 34h = 68h** |

### 2.3. Lịch sử commit chia nhỏ luân phiên trong Tuần 4 (Đối chiếu trực tiếp `git log --date=iso`)

| STT | Commit SHA | Thời điểm thực tế (UTC+07) | Tác giả GitHub | Nội dung công việc cụ thể |
| :---: | :---: | :---: | :---: | :--- |
| 1 | `06d4907` | `2026-12-31 16:03:54` | `Blayy23` (Đô) | Siết API throttling `Rate=5/s, Burst=10` (khớp `Lambda ≤ 10 concurrency`), hỗ trợ SSM Parameter Store & mở rộng lên 25 unit test. |
| 2 | `d2fe710` | `2026-12-31 16:07:10` | `PeterWeeee` (Thái) | Đồng bộ `docs/kien-truc.md` và xuất sơ đồ kiến trúc `PNG`/`PDF`/`.drawio` vào `docs/architecture/`. |
| 3 | `5aadaf2` | `2026-12-31 16:08:39` | `Blayy23` (Đô) | Thêm bộ 3 script Tuần 4: `deploy_week4.sh`, `test_week4_overall.sh` (đo latency/load) và `cleanup_week4.sh`. |
| 4 | `5b1ebaf` | `2026-12-31 16:12:15` | `PeterWeeee` (Thái) | Cập nhật `README.md` với hướng dẫn triển khai/kiểm thử/dọn dẹp 1 lệnh và chỉ mục hồ sơ 4 tuần. |
| 5 | `bdaa8fe` | `2026-12-31 17:53:09` | `PeterWeeee` (Thái) | Thiết kế lại sơ đồ kiến trúc dạng 3 tầng Trái→Phải trực quan cho trình bày và báo cáo cuối kỳ. |
| 6 | `b1a4859` | `2026-12-31 19:07:19` | `Blayy23` (Đô) | Bổ sung đủ 8 ảnh minh chứng Tuần 4 (`01` → `08`) trong `docs/week-4-evidence/`. |
| 7 | `22306fe` | `2026-12-31 19:08:05` | `Blayy23` (Đô) | Bổ sung báo cáo phân tích kiểm thử định lượng, Cost Explorer & bài học kinh nghiệm (`docs/tong-ket-ky-thuat-va-chi-phi.md`). |
| 8 | *(commit này)* | `2026-12-31 ~19:15` | `PeterWeeee` (Thái) | Hoàn thiện `docs/bao-cao-tuan-4.md` và liên kết đầy đủ hồ sơ Tuần 4 trong `README.md`. |

---

## 3. Tóm tắt kết quả Kiểm thử tổng, Cost Explorer & Dọn tài nguyên Tuần 4

*(Chi tiết phân tích chuyên sâu và bảng bài học kinh nghiệm xem tại [docs/tong-ket-ky-thuat-va-chi-phi.md](tong-ket-ky-thuat-va-chi-phi.md).)*

- **Stack triển khai thật:** `isc-stack-12310927` (`CREATE_COMPLETE`, Account `7943-5149-0850`, `us-east-1`, `LabRole`, 15 tài nguyên mang tag `Project=ImageSharingCapstone`, `Owner=24110200-24110330`).
- **25/25 Unit Tests trên CloudShell (`01`):** `Ran 25 tests in 0.082s — OK`.
- **Kiểm thử định lượng API Latency & Tải đồng thời (`03`):**
  - `GET /images`: Avg **42.7 ms** (P95 59.5) · `GET /images?tag=ball`: Avg **48.1 ms** (P95 57.1) · `GET /images/{id}`: Avg **45.0 ms** (P95 50.9) · `POST /uploads`: Avg **48.7 ms** (P95 55.2).
  - E2E ảnh JPEG (`90e2d259bb1c4b0999bae9d18f9aae59`, `VersionId: t.0IK7BFvRLYDfUZr5wjUXpfXuIBQ34H`): `init=58.6 ms`, `S3=117.5 ms`, `APPROVED=4201.1 ms`, thumbnail `37.849` bytes, tags `['ball', 'football', 'soccer', 'soccer ball', 'sport']`.
  - Tải đồng thời nhẹ (6 concurrent × 2 đợt = 12 req ≤ 10 Lambda limit): **12/12 HTTP 200**, Min `35.0 ms`, Avg `1239.5 ms`, P95 `3549.0 ms`, Max `3719.9 ms`, **4/4 Alarms `OK`** (`Errors=0`, `Throttles=0`).
  - Bảo mật & chống trùng: Strict CORS `204/403`, Auth `401/400/404`, S3 direct `403`, Duplicate `SKIPPED` (`8.20 ms`), Fake image (`25b673918f25475e82adef6c40df8e9a`) → `ERROR: INVALID_IMAGE_FORMAT` (`39.40 ms`), kiểm chứng Learner Lab chặn `ssm:PutParameter` và fallback `NoEcho` an toàn.
- **Cost Explorer & Cleanup (`05`, `06`, `07`, `08`):** Tháng 12/2026 ghi nhận 10 dịch vụ AWS với tổng chi phí **`$0.00`**. Lúc `19:07:00 UTC+07`, toàn bộ 8 nhóm tài nguyên `isc-*` xác nhận về **`[]` (0 tài nguyên)** và số dư Learner Lab là **`Used $0 of $50`**.

### Bộ 8 ảnh minh chứng Tuần 4 (`docs/week-4-evidence/`)

| STT | Tệp minh chứng | Nội dung thể hiện |
| :---: | :--- | :--- |
| 01 | [01_unit_tests_week4.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-4-evidence/01_unit_tests_week4.png) | Output **25/25 unit test PASS (`0.082s`, `OK`)** trên CloudShell (`7943-5149-0850`, `us-east-1`, `31/12/2026`). |
| 02 | [02_iac_deploy_and_security_week4.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-4-evidence/02_iac_deploy_and_security_week4.png) | `deploy_week4.sh` triển khai stack `isc-stack-12310927`, throttling `Rate=5/s, Burst=10`, kiểm chứng fallback SSM trên Lab. |
| 03 | [03_overall_latency_and_load_test.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-4-evidence/03_overall_latency_and_load_test.png) | Output `test_week4_overall.sh`: bảng latency 4 API, E2E Worker, tải đồng thời 12/12 HTTP 200, bảo mật & 4 Alarms `OK`. |
| 04 | [04_cloudwatch_dashboard_and_alarms_week4.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-4-evidence/04_cloudwatch_dashboard_and_alarms_week4.png) | CloudWatch Dashboard `isc-dashboard-12310927` có số liệu thật + 4 Alarms `OK`. |
| 05 | [05_cost_explorer_by_service.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-4-evidence/05_cost_explorer_by_service.png) | AWS Cost Explorer Console tháng 12/2026 theo 10 dịch vụ (`Total cost: $0.00`). |
| 06 | [06_cost_explorer_by_tag.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-4-evidence/06_cost_explorer_by_tag.png) | Cost Explorer API theo Service (`UsageQuantity`), theo Tag `Project` (`$0.000000`) & 15 tài nguyên sống mang tag `Project`/`Owner`. |
| 07 | [07_cleanup_verify_final.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-4-evidence/07_cleanup_verify_final.png) | Xác minh cuối đợt lúc `19:07:00 UTC+07`: toàn bộ 8 nhóm tài nguyên `isc-*` về `[]` (`0`). |
| 08 | [08_learner_lab_budget_final.png](https://github.com/PeterWeeee/image-sharing-capstone/blob/main/docs/week-4-evidence/08_learner_lab_budget_final.png) | Trạng thái Learner Lab cuối đợt (`AWS` xanh, `Used $0 of $50`). |

---

## 4. Khai báo sử dụng AI (Appendix B — Chi tiết theo hạng mục)

| Hạng mục công việc | Công cụ AI | Nội dung trao đổi / hỗ trợ | Cách sinh viên kiểm chứng & hoàn thiện |
| :--- | :--- | :--- | :--- |
| **Tinh chỉnh IaC & SSM (`template.yaml`, `api_handler.py`)** | Google Antigravity (Gemini) | Gợi ý điều chỉnh throttling theo giới hạn `Lambda ≤ 10 concurrency` và cơ chế đọc SSM Parameter Store có fallback. | Chạy kiểm chứng 25/25 unit test, deploy thật lên `us-east-1`, xác nhận thực tế Learner Lab chặn `ssm:PutParameter` và fallback `NoEcho` chạy ổn định; giải thích được từng dòng. |
| **Script kiểm thử định lượng (`test_week4_overall.sh`)** | Google Antigravity (Gemini) | Gợi ý cấu trúc đo Min/Avg/P95/Max latency và bắn 6 request song song bằng `ThreadPoolExecutor`. | Trực tiếp chạy trên CloudShell (`16:30 UTC+07`), đối chiếu số liệu với CloudWatch Dashboard & Alarms (`12/12 HTTP 200`, `0 throttle`). |
| **Sơ đồ kiến trúc & Báo cáo tổng kết** | Google Antigravity (Gemini) | Hỗ trợ rà soát Rubric Mục 2.3/5, gợi ý bố cục sơ đồ 3 tầng và cấu trúc Final Report 9 phần chuẩn. | Sinh viên tự duyệt lại sơ đồ theo đúng tài nguyên đã triển khai, tự quay & biên tập Video Demo live trên AWS, đối chiếu 100% số liệu thật, SHA commit & tự ôn tập vấn đáp. |

*Tóm tắt nguyên tắc:* AI chỉ đảm nhận vai trò hướng dẫn, gợi ý phương án, tra cứu cú pháp và hỗ trợ rà soát kỹ thuật là chính; phần lớn công việc chốt thiết kế, vận hành AWS Learner Lab, kiểm thử, quay video demo trực tiếp, đối chiếu minh chứng, quản lý GitHub và tự ôn tập vấn đáp là do hai sinh viên trực tiếp thực hiện.

---

## 5. Danh mục hồ sơ bàn giao cuối kỳ (`P666_24110200_24110330`)

- **Báo cáo tổng kết cuối kỳ:** `Final_Report_P666_24110200_24110330.pdf` (và `.docx`, đầy đủ 9 mục + Appendix A & B).
- **Sơ đồ kiến trúc:** `architecture-diagram.png`, `architecture-diagram.pdf`, `architecture-diagram.drawio`.
- **Repository GitHub:** https://github.com/PeterWeeee/image-sharing-capstone (đủ mã nguồn, IaC, 25 unit test, scripts, `README.md` và lịch sử commit của cả 2 sinh viên).
- **Minh chứng 4 tuần:** `evidence/week-1-evidence/` → `week-4-evidence/` (38 tệp gốc không chỉnh sửa).
- **Video Demo:** `Demo_Video.mp4` (≤ 10 phút, quay live trên AWS với sự tham gia của cả Thái và Đô).
- **Báo cáo chi phí & dọn dẹp:** Ảnh Cost Explorer (`05`, `06`), xác minh cleanup (`07`), ngân sách Lab (`08`) và `docs/tong-ket-ky-thuat-va-chi-phi.md`.

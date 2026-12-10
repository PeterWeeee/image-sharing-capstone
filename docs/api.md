# Hợp đồng API đề xuất

| Phương thức và đường dẫn | Yêu cầu | Phản hồi |
| --- | --- | --- |
| `POST /uploads` | JSON `{"contentType":"image/jpeg"}` và mã upload demo qua HTTPS | `201`, `imageId`, `upload.url`, `upload.fields` |
| `GET /images/{id}` | ID của ảnh | `200`, `imageId`, `status`. Với ảnh `APPROVED`, thêm `tags`, `thumbnailUrl` và `originalUrl`. ID chưa tồn tại trả `404`. |
| `GET /images?tag=bicycle` | Một tag, chuẩn hóa chữ thường | `200`, `items` gồm ảnh đã duyệt có tag tương ứng |
| `GET /images` | Không truyền tag | `200`, `items` gồm ảnh đã duyệt |

Ảnh chuyển từ `PENDING` sang `PROCESSING`, rồi sang `APPROVED`, `REJECTED` hoặc `ERROR`. API cấp URL đọc khi ảnh đã duyệt.

DynamoDB dùng hai khóa chuỗi `PK` và `SK`. Bản ghi ảnh dùng `IMAGE#<id>` / `META`. Mỗi nhãn đã chuẩn hóa dùng `TAG#<tag>` / `<createdAt>#<id>`. Gallery dùng `FEED#APPROVED` / `<createdAt>#<id>`. Dùng `Query` cho tìm kiếm và gallery.

# Nguồn ảnh thử

Tệp `originals/football.jpg` trong phiên thử là bản *Football Pallo valmiina-cropped.jpg*. Ảnh gốc do Christopher Bruno chụp, bản cắt do Sir James thực hiện. Tệp dùng để thử trùng mã SHA-1 với bản đăng trên Wikimedia Commons. Ảnh được sử dụng theo CC BY-SA 3.0.

[Trang ảnh và ghi công](https://commons.wikimedia.org/wiki/File:Football_Pallo_valmiina-cropped.jpg) · [Giấy phép CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/)

## Ảnh fixture cục bộ (Unit Tests Tuần 2–3)

Trong bộ unit test cục bộ (`tests/test_worker_handler.py`), các ảnh JPEG/PNG thử nghiệm (kích thước hợp lệ, ảnh RGBA, ảnh quá nhỏ) được sinh tự động trong bộ nhớ bằng thư viện `Pillow` (`Image.new(...)`), không lưu tệp ảnh ngoài vào repo và không sử dụng ảnh có bản quyền của bên thứ ba. Các ca kiểm duyệt bị chặn (`REJECTED`) trong unit test dùng dữ liệu mô phỏng từ `FakeRekognitionClient`.

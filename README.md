# Panda iOS App (`Panda.ipa`)

Ứng dụng iOS native (Swift + `WKWebView`) liên kết trực tiếp với `https://pandadev.site`:
- **Toàn màn hình** (tự đổi màu thanh trạng thái iOS Sáng/Tối theo giao diện Live).
- **Vuốt xuống để tải lại** (`UIRefreshControl`) + vuốt cạnh trái để quay lại.
- **Lưu đăng nhập bền vững** (`WKWebsiteDataStore.default()`).
- **Quản trị website & Đồng bộ giao diện tức thì (Web + App)**: Admin vào `/ceo/live_ui.php` ngay trong app, bấm chọn giao diện cho **Toàn bộ mọi người** hoặc **Riêng 1 user** → đổi ngay không cần tải lại trang.
- **Auto-Update App**: Tự kiểm tra phiên bản mới qua `/ajax/live_ui.php?action=app_manifest` mỗi khi mở app.

## Cách xuất file `Panda.ipa` (2 phút trên GitHub Actions miễn phí)
1. Tạo 1 repository mới trên GitHub (Public hoặc Private đều được).
2. Tải toàn bộ file trong thư mục này lên nhánh `main` (hoặc gửi GitHub Token để AI đẩy & tải `.ipa` tự động).
3. Vào tab **Actions** → workflow **Build Panda iOS IPA** tự chạy trên `macos-latest` và xuất file **`Panda.ipa`** ở mục **Artifacts** và **Releases**.
4. Cài `Panda.ipa` lên iPhone bằng **ESign / Sideloadly / AltStore / SideStore / TrollStore** hoặc chứng chỉ `.p12`.

# VocaBook (Android)

Trình duyệt nghe truyện chữ gọn nhẹ cho Android — tích hợp bộ lọc truyện tiếng Việt, khung đọc highlight câu và tự động chuyển chương bằng Android TTS, **không yêu cầu quyền Trợ năng hay Overlay** (an toàn tuyệt đối với Google Play Protect và ứng dụng ngân hàng).

## Tính năng chính
- **Trình duyệt web truyện đầy đủ:** thanh địa chỉ thông minh (nhập URL bất kỳ hoặc từ khóa tìm kiếm Google), giả lập User-Agent Chrome Android, quản lý **Dấu trang (Bookmarks)** lưu sẵn các web truyện yêu thích.
- **Khung đọc Audio dịu mắt (AMOLED Dark Slate × Teal):** font chữ Serif dễ đọc, highlight câu đang phát, chạm vào bất kỳ câu nào để nhảy tới nghe từ câu đó.
- **Bộ lọc truyện chữ tiếng Việt (`StoryTextProcessor`):**
  - Lọc sạch ký hiệu rác (`~`, `*`, `***`, `【】`, `『』`, emoji, URL), giữ ngữ nghĩa khoảng số (`10~20` → `10 đến 20`).
  - Tự dò bắt đầu đọc từ dòng `Chương ...` / `Chapter ...` và cắt bỏ bình luận/điều hướng cuối chương.
- **Tự động chuyển chương:** tự nhận diện nút *"Chương tiếp" / "Chương sau"* (có ô nhập CSS selector tùy chỉnh) để chuyển sang chương mới và đọc tiếp.
- **An toàn 100%:** chỉ xin duy nhất quyền `INTERNET` — không dùng `AccessibilityService`, không dùng `SYSTEM_ALERT_WINDOW`.

## Build từ mã nguồn
```powershell
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```
File APK xuất tại: `build/app/outputs/flutter-apk/app-release.apk`.

## Bản quyền
Dự án cá nhân được phát triển độc lập bởi **hieutm-software**.

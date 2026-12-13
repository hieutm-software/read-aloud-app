# VocaBook (Android)

Ứng dụng Android nghe truyện chữ nổi trên trình duyệt di động (Brave, Chrome, Firefox, Edge...), phát triển độc lập bởi **hieutm-software** bằng **Flutter + Kotlin Native**.

## Tính năng chính
- **Thanh điều khiển nổi kéo thả (`FloatingOverlayManager`):** hiển thị gọn trên trình duyệt với nút `▶`/`❚❚`, Dừng (`■`), Chuyển chương tiếp (`⏭`), đổi nhanh tốc độ (`1×` – `1.8×`), viền sáng báo trạng thái đang đọc.
- **Bộ xử lý văn bản truyện tiếng Việt (`StoryTextProcessor`):**
  - Tự lọc ký hiệu rác (`~`, `*`, `***`, `【】`, `『』`, emoji, URL) và giữ ngữ nghĩa khoảng số (`10~20` → `10 đến 20`).
  - Tự dò bắt đầu đọc từ dòng tiêu đề chương (`Chương ...`, `Chapter ...`, `Quyển ...`) và cắt bỏ bình luận/quảng cáo cuối chương.
- **Tự động cuộn & tự chuyển chương (`ReadAloudAccessibilityService`):**
  - Đọc trực tiếp văn bản trên trình duyệt qua Android TTS (`vi-VN`), có bộ nhớ chống lặp câu giữa các lần cuộn.
  - Tự động cuộn xuống đọc tiếp và tự tìm bấm nút *"Chương tiếp" / "Chương sau"* khi hết chương.
- **Kiến trúc bảo mật tuyệt đối (Offline-first):**
  - **Không khai báo quyền `INTERNET`** — Android khóa cứng kết nối mạng ở tầng hệ điều hành.
  - Khóa phạm vi Trợ năng chỉ chạy trên danh sách trình duyệt cho phép, bỏ qua hoàn toàn `EditText` và mọi trường mật khẩu (`isPassword`).
  - Chỉ đọc màn hình đúng lúc người dùng bấm `▶`, không lưu nội dung màn hình ra bộ nhớ.

## Hướng dẫn cài đặt & cấp quyền trên Android
1. Cài file `app-release.apk` lên điện thoại.
2. Mở **VocaBook** → cấp 2 quyền hệ thống:
   - **Hiển thị trên ứng dụng khác** *(Overlay)*.
   - **Trợ năng / Khả năng truy cập** → chọn **Ứng dụng đã tải xuống** → bật **VocaBook Đọc Truyện**.
   - *(Android 13+/HyperOS nếu bị báo "Cài đặt bị hạn chế": vào **Thông tin ứng dụng → ⋮ → Cho phép cài đặt bị hạn chế**, rồi quay lại bật Trợ năng.)*
3. Bấm **"Bật thanh nổi đọc truyện"** → mở chương truyện trên **Brave / Chrome** → bấm `▶` trên thanh nổi để nghe.

## Build từ mã nguồn
Yêu cầu: Flutter SDK (≥ 3.50), JDK 17, Android SDK.

```powershell
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

File APK xuất tại: `build/app/outputs/flutter-apk/app-release.apk`.

## Bản quyền
Dự án cá nhân được viết độc lập bởi **hieutm-software**.

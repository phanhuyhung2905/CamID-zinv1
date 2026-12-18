# CamID – Nhiếp ảnh trong tầm tay (`zinv1.ipa`)

Ứng dụng nhiếp ảnh và chỉnh sửa ảnh chuyên nghiệp trên iOS viết thuần bằng **Swift / SwiftUI**, hoạt động 100% tiếng Việt và hoàn toàn ngoại tuyến.

## Cấu trúc kiến trúc dự án
- `App/`: Điểm vào ứng dụng, Splash, Onboarding, điều hướng 5 tab (`Máy ảnh`, `Chỉnh ảnh`, `Khám phá`, `Thư viện`, `Cá nhân`).
- `Core/`: Bảng màu cao cấp (`#101114`, `#08090B`, `#F5F5F5`, `#D6B779`, `#24262B`), tiện ích xử lý ảnh & xuất định dạng JPEG/HEIF/PNG.
- `Models/`: Công thức chỉnh màu không phá hủy, dữ liệu SwiftData (`SavedEditProject`, `CustomColorPreset`, `FavoritePresetEntry`, `LessonProgressEntry`, `EditHistoryRecord`), EXIF & bài học.
- `Services/`: Bộ xử lý ảnh Core Image + Metal (`ImageProcessingEngine`), quản lý Thư viện Photos (`PhotoLibraryService`), lưu trữ cài đặt (`PreferencesStore`).
- `Camera/`: Máy ảnh AVFoundation phần cứng thật (ISO, màn trập, EV, lấy nét, cân bằng trắng, chuyển ống kính thật, flash, đếm ngược, hẹn giờ, chụp liên tục, định dạng hỗ trợ) và 6 lớp Trợ lý bố cục + cảm biến nghiêng CoreMotion.
- `PhotoEditor/`: Trình chỉnh ảnh 1 chạm ưu tiên hàng đầu, nội suy cường độ bộ màu 0–100%, 15 thanh thủ công, Phòng chỉnh màu nâng cao (Đường cong RGB từng kênh, HSL 8 dải, Chia tông, Chọn lọc màu, Hạt phim, Tối góc, Làm mờ hậu cảnh), Cắt & Xoay, So sánh trước/sau dạng kéo, Chỉnh hàng loạt, Lưu dự án.
- `Presets/`: **63 bộ màu độc quyền** có công thức riêng biệt theo 10 danh mục (Điện ảnh, Hoài cổ, Trong trẻo, Hàn Quốc, Nhật Bản, Đường phố, Chân dung, Phong cảnh, Đen trắng, Sáng tạo).
- `ImageAnalysis/`: Đọc EXIF/TIFF/GPS thực tế (không bịa dữ liệu), biểu đồ RGB Histogram và nhận diện ngữ cảnh Vision.
- `Learning/`: Trung tâm học nhiếp ảnh gồm 14 bài học tiếng Việt có hình minh họa, ví dụ thực tế, mẹo và bài tập.
- `Gallery/`: Thư viện quản lý ảnh chụp, Album, Yêu thích, Dự án đã lưu và Lịch sử chỉnh sửa.
- `Settings/`: Màn hình Cá nhân, Bộ màu yêu thích, Bộ màu cá nhân, Cài đặt và Giới thiệu ứng dụng.

## Hướng dẫn build trên máy Mac (Xcode)
```bash
brew install xcodegen
xcodegen generate
open CamID.xcodeproj
```
Chọn thiết bị iPhone thật → chọn Team ký chứng chỉ của bạn → bấm **Run (⌘R)**.

## Build `.ipa` tự động trên Cloud (GitHub Actions)
Dự án đi kèm `.github/workflows/build-ipa.yml` tự động chạy trên `macos-15` và xuất file **`zinv1.ipa`** cài được qua Sideloadly / AltStore / SideStore.

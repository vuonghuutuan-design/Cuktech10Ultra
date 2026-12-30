# CUKTECH 10 Ultra — Flutter BLE Controller

Ứng dụng Flutter điều khiển và giám sát củ sạc **CUKTECH 10 Ultra** (`njcuk.fitting.ad1204`, Product ID `0x660E`) qua **Bluetooth Low Energy (BLE `0xFE95`)** với giao thức bảo mật **MiOT**, đồng bộ/nhập Token từ Xiaomi Cloud và đầy đủ chế độ **XEM THỬ (Demo)**.

## Tính năng chính

- **Dashboard trực quan**: Tổng công suất theo thời gian thực, lưới 2x2 cho 4 cổng `C1 / C2 / C3 / A` (bật/tắt cổng, `W / V / A`, giao thức đang sạc `PD Fixed / PD PPS / UFCS / Chưa cắm`), hẹn giờ tắt từng cổng, ngắt tự động theo giới hạn `Wh`, 4 chế độ sạc (`Tự động`, `Ưu tiên Apple`, `Ưu tiên 1 cổng`, `Cân bằng`), cấu hình `Màn hình củ sạc` và reset mềm.
- **BLE MiOT & Đồng bộ Token**:
  - Quét gói quảng bá BLE `0xFE95`, xác thực bắt tay Phase A/B (HKDF-SHA256 + HMAC-SHA256) và trao đổi MiOT TLV mã hoá AES-128-CCM.
  - 3 cách đồng bộ/nhập `token` & `beaconkey`: quét mã QR Xiaomi Cloud, đăng nhập tài khoản + 2FA (SMS/Email), hoặc nhập trực tiếp chuỗi/JSON.
- **Biểu đồ & Giao thức (`PIID 21`)**: Biểu đồ công suất đa đường trực tiếp, mô phỏng mặt trước củ sạc, thanh tải tổng 120W và bật/tắt nhanh từng giao thức (`PD / PPS / UFCS / SCP`).
- **Lịch sử Wh & Xuất CSV**: Tích phân năng lượng hình thang lưu SQLite, thống kê KPI, heatmap 90 ngày, tỷ trọng giao thức và xuất/chia sẻ CSV.
- **Tuỳ biến & Chẩn đoán**: 5 giao diện tối, tuỳ biến tiêu đề/liên hệ, theo dõi chất lượng kết nối BLE và console log giao thức.

## Cấu trúc thư mục

- `lib/models/charger_models.dart` — Mô hình cổng sạc, chế độ, lịch sử và thông số BLE.
- `lib/protocol/` — Mã hoá MiOT (`miot_crypto.dart`) và codec TLV (`cuktech_protocol.dart`).
- `lib/services/` — Điều khiển BLE (`ble_controller.dart`), đồng bộ Xiaomi Cloud (`xiaomi_cloud_service.dart`), lưu trữ Wh SQLite & CSV (`energy_storage_service.dart`).
- `lib/state/charger_provider.dart` — Quản lý trạng thái Demo & thiết bị thật.
- `lib/ui/` — Theme và 4 màn hình chính (`dashboard_tab.dart`, `charts_protocols_tab.dart`, `history_tab.dart`, `devices_token_tab.dart`).

## Kiểm thử & Build

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

> Yêu cầu Android `minSdk 24`, `compileSdk 37`. Bản release mặc định ký bằng debug keystore phục vụ cài đặt thử nghiệm trực tiếp.

<div align="center">
  <img src="Superlight/playbook.png" alt="Superlight" width="84"/>
  <h1>Superlight</h1>
  <p>Làm sạch Windows 10 &amp; 11 gọn nhẹ, riêng tư và giữ nguyên tính năng hằng ngày.</p>
  <p>
    <a href="https://github.com/nyxvergil/Superlight/releases">Tải Superlight.apbx</a> ·
    <a href="https://Strikeos.site">Strikeos.site</a> ·
    <a href="https://discord.gg/strikeos">Discord</a>
  </p>
</div>

---

## Superlight làm gì?

Superlight tinh gọn trực tiếp trên bản Windows bạn đang dùng — không cần cài lại máy bằng ISO chỉnh sửa. Tất cả cấu hình đều công khai để bạn tự kiểm tra.

| Nhóm | Thay đổi trên máy |
| :--- | :--- |
| **Gọn nhẹ & Riêng tư** | Gỡ ứng dụng rác cài sẵn (kể cả app hãng trên laptop HP, Dell, Lenovo), tắt thu thập dữ liệu, quảng cáo gợi ý và các tiến trình chạy ngầm không cần thiết |
| **Giao diện thoáng sạch** | Tinh gọn Start Menu, Taskbar, File Explorer và đặt hình nền Superlight; vẫn giữ nguyên giao diện Sáng / Tối bạn đang chọn |
| **Giữ nguyên thiết yếu** | Windows Security (Defender), Windows Update, Microsoft Store, Camera, Wi-Fi, Bluetooth, Âm thanh, Máy in, mạng nội bộ LAN và hỗ trợ đầy đủ game / anti-cheat |

> [!Note]
> Superlight tập trung làm sạch Windows cho công việc, học tập và giải trí hằng ngày. Nếu bạn cần tinh chỉnh chuyên sâu để tối ưu hiệu năng gaming và độ trễ phần cứng, xem thêm tại [Discord](https://discord.gg/strikeos) hoặc [Strikeos.site](https://Strikeos.site).

---

## Hướng dẫn cài đặt

1. Cập nhật Windows và khởi động lại máy nếu đang có bản cập nhật chờ hoàn tất. Tạm tắt phần mềm diệt virus bên thứ ba nếu đang cài.
2. Tải [**AME Beta**](https://amelabs.net) và tệp `Superlight.apbx` tại [Releases](https://github.com/nyxvergil/Superlight/releases).
3. Mở AME Beta, kéo tệp `Superlight.apbx` vào chương trình, chọn các tùy chọn phù hợp rồi khởi động lại máy khi hoàn tất.

> [!Important]
> Superlight tạo điểm khôi phục hệ thống (`Superlight Pre-Deploy`) trước khi áp dụng thay đổi. Để quay lại trạng thái trước khi chạy, nhấn `Win + R` → nhập `rstrui.exe` (yêu cầu System Protection đang bật trên ổ cài Windows).

### Phiên bản hỗ trợ

Hoạt động trên cả **Windows Home** và **Windows Pro**:

- **Windows 10:** `22H2` (Build `19045`)
- **Windows 11:** `22H2` (`22621`), `23H2` (`22631`), `24H2` (`26100`), `25H2` (`26200`), `26H2` (`26300`) và các bản Insider (`27600`, `27700`)

### Tùy chọn khi cài đặt

| Tùy chọn | Mặc định | Ý nghĩa |
| :--- | :---: | :--- |
| **Menu chuột phải cổ điển** | Bật | Dùng menu chuột phải đầy đủ kiểu Windows 10 trên Windows 11 |
| **Giữ Microsoft Edge** | Bật | Giữ nguyên trình duyệt Edge; tắt nếu bạn dùng trình duyệt khác *(tự động bỏ qua gỡ nếu không phát hiện trình duyệt thay thế, và luôn giữ Edge WebView2)* |
| **Tắt Copilot, Recall & Windows AI** | Bật | Tắt các tính năng AI gợi ý, chụp màn hình Recall và AI trong Notepad |
| **Giữ Microsoft OneDrive** | Tắt | Gỡ OneDrive nếu bạn không đồng bộ đám mây *(tự động giữ lại nếu có file chỉ lưu online hoặc sao chép dữ liệu cục bộ bị lỗi/timeout)* |
| **Giữ Xbox & Gaming Services** | Bật | Giữ trọn vẹn dịch vụ Xbox, Game Bar và PC Game Pass |

---

## Minh bạch & Mã nguồn

- **Chi tiết kỹ thuật:** [Danh sách ứng dụng UWP bị gỡ](Docs/UWP%20README.md) · [Danh sách dịch vụ hệ thống điều chỉnh](Docs/Services%20README.md)
- **Mã nguồn Playbook:** [Superlight/](Superlight/) · [AME Beta CLI](https://github.com/Ameliorated-LLC/trusted-uninstaller-cli/tree/public/TrustedUninstaller.CLI)
- **Hỗ trợ & Báo lỗi:** [Discord](https://discord.gg/strikeos) · [GitHub Issues](https://github.com/nyxvergil/Superlight/issues)

---

## Giấy phép

Phát hành theo [GNU Affero General Public License v3.0](LICENSE). Ngoại trừ phần mã nguồn thuộc phạm vi **AGPLv3**, tên gọi và bộ nhận diện **Superlight** được giữ quyền cho các bản phát hành chính thức.

> [!NOTE]
> Superlight thêm mục **Take Ownership** (`takeown` + `icacls`) vào menu chuột phải cho file, `.dll` và thư mục không phải thư mục gốc hệ thống (không ghi đè `exefile\shell\runas`). Không dùng thao tác này lên thư mục con hệ thống như `C:\Windows\System32\drivers`.
>
> Việc sử dụng playbook hoàn toàn là quyết định của bạn. Nếu bạn chọn sử dụng, chúng tôi vẫn luôn sẵn sàng hỗ trợ trong khả năng có thể.

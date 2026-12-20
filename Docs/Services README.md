# Điều chỉnh Service

Áp dụng cho **Superlight** (`03-Services.yml`). Chỉ tác động khi service tồn tại trên hệ điều hành.

## Service bị tắt (`Startup = 4` — Disabled)

### Telemetry & chẩn đoán
- `DiagTrack` — Connected User Experiences and Telemetry
- `dmwappushservice` — Device Management Wireless Application Protocol
- `WerSvc` — Windows Error Reporting Service
- `wercplsupport` — Problem Reports and Solutions Control Panel Support
- `TroubleshootingSvc` — Recommended Troubleshooting Service
- `diagnosticshub.standardcollector.service` — Microsoft Diagnostics Hub
- `Telemetry` — Intel/Telemetry service (nếu có)
- `dps` — Diagnostic Policy Service
- `WdiServiceHost` — Diagnostic Service Host
- `WdiSystemHost` — Diagnostic System Host
- `Wecsvc` — Windows Event Collector
- `InventorySvc` — Application Experience / Inventory Service
- `diagsvc` — Diagnostic Execution Service
- `uhssvc` — Update Health Service
- `whesvc` — Windows Health Telemetry Service

### Theo dõi & dịch vụ nền không cần thiết
- `PcaSvc` — Program Compatibility Assistant Service
- `CscService` — Offline Files
- `TrkWks` — Distributed Link Tracking Client
- `OneSyncSvc` — Sync Host
- `dam` — Desktop Activity Moderator
- `bam` — Background Activity Moderator
- `GpuEnergyDrv` — GPU Energy Driver
- `tcpipreg` — TCP/IP Registry Compatibility
- `fhsvc` — File History Service
- `MapsBroker` — Downloaded Maps Manager
- `RetailDemo` — Retail Demo Service
- `wisvc` — Windows Insider Service
- `WpcMonSvc` — Parental Controls
- `PhoneSvc` — Phone Service
- `SEMgrSvc` — Payments and NFC/SE Manager
- `WalletService` — Wallet Service
- `SharedRealitySvc` — Spatial Data Service
- `RemoteRegistry` — Remote Registry
- `AJRouter` — AllJoyn Router Service
- `WwanSvc` — WWAN AutoConfig (Mobile Broadband)
- `UCPD` — User Choice Protection Driver
- `WMPNetworkSvc` — Windows Media Player Network Sharing Service
- `Fax` — Fax Service
- `MessagingService` — Messaging Service
- `DialogBlockingService` — Dialog Blocking Service
- `AssignedAccessManagerSvc` — Assigned Access Manager Service (Kiosk)
- `AppVClient` — Microsoft App-V Client
- `RemoteAccess` — Routing and Remote Access
- `shpamsvc` — Shared PC Account Manager
- `edgeupdatem` — Microsoft Edge Update Service (chỉ tắt khi bỏ chọn `keep-edge`)

## Service được giữ nguyên / bảo vệ

### Hệ thống & phần cứng thiết yếu (`Automatic = 2` hoặc `Manual = 3`)
- `WSearch` (`2`) — Windows Search
- `Spooler` (`2`) — Print Spooler (máy in)
- `WlanSvc` (`2`) — WLAN AutoConfig (Wi-Fi)
- `Audiosrv` (`2`) & `AudioEndpointBuilder` (`2`) — Âm thanh Windows
- `condrv` (`2`) — Console Driver
- `bthserv` (`3`) & `BTAGService` (`3`) — Bluetooth
- `WbioSrvc` (`3`) — Windows Biometric Service (vân tay/khuôn mặt)
- `SensorService` (`3`), `SensrSvc` (`3`), `SensorDataService` (`3`) — Cảm biến thiết bị
- `edgeupdate` (`3`) — Giữ ở chế độ Manual để Edge WebView2 hoạt động khi bỏ Edge
- `NetBT` — Không bị tắt, đảm bảo chia sẻ máy in và thư mục nội bộ LAN theo tên máy

### Windows Update & Microsoft Store (`Manual = 3`)
- `wuauserv`, `bits`, `UsoSvc`, `WaaSMedicSvc`

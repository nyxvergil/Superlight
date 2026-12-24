# Ứng dụng UWP bị gỡ bỏ

Áp dụng cho **Superlight** (`01-Debloat.yml`). Các gói chỉ bị gỡ khi tồn tại trên bản Windows đang cài.

## Gỡ mặc định

### Ứng dụng & bloat bên thứ ba
- `3DViewer`, `ACGMediaPlayer`, `ActiproSoftwareLLC`, `AdobePhotoshopExpress`
- `Amazon.com.Amazon`, `AmazonVideo.PrimeVideo`, `BookingApp`, `HULULLC.HULUPLUS`, `LinkedInforWindows`
- `Asphalt8`, `AutodeskSketchBook`, `BubbleWitch3Saga`, `CaesarsSlots`, `CandyCrush`, `CamoStudio`, `COOKINGFEVER`, `CyberLinkMediaSuiteEssentials`
- `Disney`, `DrawboardPDF`, `Duolingo`, `EclipseManager`, `FarmHeroesSaga`
- `Facebook`, `Fitbit`, `Flipboard`, `Flipgrid`
- `HiddenCity`, `iHeartRadio`, `Instagram`, `LiveWallpaper`, `MarchofEmpires`, `Minecraft`, `Netflix`, `NYTCrossword`
- `Pandora`, `PhototasticCollage`, `PicsArt`, `Pinterest`, `Plex`, `PolarrPhotoEditor`
- `Roblox`, `RoyalRevolt`, `Shazam`, `SlingTV`, `Spotify`, `TikTok`, `TuneInRadio`, `Twitter`, `Viber`, `WhatsApp`, `WinZip`, `Wunderlist`, `XING`

### Ứng dụng OEM quảng cáo / trial cài sẵn (HP / Dell / Lenovo / khác)
- **HP:** `HPAIExperienceCenter`, `HPSureShieldAI`, `HPConnectedMusic`, `HPConnectedPhoto`, `HPEasyClean`, `HPFileViewer`, `HPJumpStarts`, `HPPrivacySettings`, `HPQuickDrop`, `HPRegistration`, `HPSystemInformation`, `HPWelcome`, `HPWorkWell` *(giữ nguyên `HPPrinterControl`, `HPPowerManager`, `HPQuickTouch`, `myHP`, `HPDesktopSupportUtilities`, `HPPCHardwareDiagnostics`, `HPSupportAssistant`)*
- **Dell:** `DellDigitalDelivery`, `DellMobileConnect` *(giữ nguyên `DellSupportAssist`)*
- **Lenovo:** `LenovoWelcome` *(giữ nguyên `LenovoCompanion` / `LenovoVantageService`)*
- **Khác:** `McAfee`, `WildTangent`

### Ứng dụng Microsoft dư thừa
- `AssignedAccessLockApp`, `Microsoft.BingNews`, `Microsoft.BingWeather`, `Microsoft.BingFinance`, `Microsoft.BingSports`, `Microsoft.BingSearch`
- `Clipchamp`, `CommsPhone`, `CrossDevice` / `CrossDeviceResume`, `DesktopSpotlight`, `DesktopStickerEditor`, `DevHome`
- `FamilyValueProp`, `FeedbackHub`, `GetHelp`, `Getstarted`, `ECApp`, `M365Companions`, `Messaging`, `MicrosoftJournal`, `MicrosoftOfficeHub`, `MicrosoftPowerBIForWindows`
- `MixedReality.Portal`, `MSTeams` / `MicrosoftTeamsforSurfaceHub`, `NetworkSpeedTest`
- `Office.Excel`, `Office.PowerPoint`, `Office.Word`, `OneCalendar`, `OneConnect`, `OneNote`
- `OutlookForWindows`, `OutlookPWA`, `windowscommunicationsapps` (Mail & Calendar)
- `People`, `PeopleExperienceHost`, `PowerAutomate`, `Print3D`, `QuickAssist`, `SecureAssessmentBrowser`
- `SkypeApp`, `Solit*`, `StartExperiencesApp`, `Sway`, `Todos`, `Wallet`
- `WebExperience` (Widgets), `WidgetsPlatformRuntime`, `Whiteboard`
- `WindowsAlarms`, `WindowsMaps`, `WindowsPhone`, `WindowsSoundRecorder`, `YourPhone`, `Zune*`
- `Microsoft.549981C3F5F10` (Cortana), `Microsoft.Advertising*`, `Ink.Handwriting.Main.Store.en-US1.0`

## Gỡ theo tùy chọn trong AME Wizard

- **`disable-ai-copilot`** (mặc định bật): `Recall`, `*AIChat*`, `*Client.CoreAI*`, `*Copilot*`, `*Windows.AIHub*`, `*Client.AIX*`, `*MicrosoftWindows.Recall*`, `Microsoft.Windows.AugLoop.CBS*` (kèm tắt AI trong Notepad)
- **`!keep-edge`** (mặc định giữ Edge): tự động bỏ qua nếu không có trình duyệt thay thế; khi có thì gỡ `Microsoft.MicrosoftEdge*`, `Microsoft.MicrosoftEdge.Stable*`, `Microsoft.MicrosoftEdgeDevToolsClient*`, `Microsoft.Edge.GameAssist*` và Win32 Edge qua `EdgeRemovalHelper.ps1` (**luôn giữ lại Edge WebView2 Runtime**)
- **`!keep-onedrive`** (mặc định gỡ khi an toàn): `OneDriveCleanup.ps1` kiểm tra file Cloud-only trước khi gỡ; sao chép dữ liệu cục bộ bằng `robocopy /E` (không `/MOVE`) và dừng ngay nếu lỗi/timeout trước khi đổi đường dẫn thư mục hay gỡ OneDrive
- **`!keep-xbox`** (mặc định giữ Xbox): `*GamingApp*`, `*XboxApp*`, `*XboxGameOverlay*`, `Microsoft.UWPXboxLiveEvents*` (tự động bỏ qua khóa `ms-gamebar` trên CPU AMD Dual-CCD X3D)

## Thành phần luôn được giữ lại

- **Microsoft Store**: `WindowsStore`, `StorePurchaseApp`
- **Phần cứng & tiện ích cơ bản**: `WindowsCamera`, `WindowsCalculator`, `Windows.Photos`, `WindowsNotepad`, `WindowsTerminal`, `Paint`, `ScreenSketch`, `StickyNotes`, `WindowsBackup`, `SecHealthUI` (Windows Security)
- **Âm thanh & phần mềm điều khiển Laptop OEM**: `Dolby`, `HP Power Manager`, `myHP`, `HP QuickTouch`, `HP Support Assistant`, `HP Diagnostics`, `Lenovo Vantage`, `Dell SupportAssist`
- **Runtime & Codec**: Edge WebView2 Runtime, bộ giải mã ảnh/video (`HEIF`, `VP9`, `WebP`, `RawImage`, `WebMedia`)

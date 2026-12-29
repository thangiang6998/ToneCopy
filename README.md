# ToneCopy — Kho Công Thức Màu Cho Apple Photos (iOS 17+)

**ToneCopy** là ứng dụng iOS xây dựng bằng **Swift 5.9+ & SwiftUI**, mô phỏng trải nghiệm cốt lõi tối giản kiểu **TonePod**:
- Giao diện Dark Mode sang trọng, mượt mà.
- Lọc nhanh theo danh mục: *Tất cả, Warm Film, Clean White, Sửa ám đèn sân khấu, Hàn Quốc, Đường phố, Đen trắng*.
- **Nhấn giữ** thẻ công thức để xem ảnh gốc **Before**, thả tay xem **After** (render tự động bằng `CoreImage` từ 2 ảnh gốc trong Assets để giảm dung lượng IPA).
- Màn hình chi tiết có **thanh kéo so sánh Trước/Sau**, hỗ trợ **Thử trên ảnh của bạn** bằng `PhotosPicker` gốc của iOS 17, hiển thị đầy đủ **13+ thông số Apple Photos**.
- Nút **Copy công thức** nạp payload `PHAdjustmentData` / `.aae` vào `UIPasteboard.general`, kèm Toast hướng dẫn và nút mở nhanh ứng dụng Ảnh (`photos-redirect://`).
- **Đọc ngược công thức từ ảnh mẫu (`ImageRecipeAnalyzer`):** Chọn bất kỳ ảnh nào tải từ mạng (Instagram/Pinterest/Xiaohongshu…) để phân tích histogram, vùng sáng/tối, nhiệt độ màu, tint, độ bão hòa, viền tối và độ sắc nét → xuất ngay bộ thông số Apple Photos kèm thanh trượt tinh chỉnh, xem thử Before/After, **Copy công thức** hoặc **Lưu vào kho** (hỗ trợ thêm tùy chọn **Ảnh gốc đối chiếu** để tăng độ chính xác).
- Tích hợp **34 công thức** sẵn có trong `ToneCopy/Resources/Recipes.json`, trong đó có **8 công thức chuyên sửa ám đèn sân khấu** (tím, đỏ, xanh dương LED, xanh lá, hồng neon, hỗn hợp, spotlight, khử nhiễu concert).

---

## Cấu trúc dự án

```text
.
├── project.yml                                # Cấu hình XcodeGen
├── .github/workflows/build-ipa.yml            # GitHub Actions build ToneCopy.ipa unsigned
├── scripts/extract_aae.py                     # Công cụ trích xuất .aae -> Recipes.json
└── ToneCopy/
    ├── Info.plist
    ├── App/ToneCopyApp.swift
    ├── Theme/AppTheme.swift
    ├── Models/
    │   ├── RecipeCategory.swift
    │   └── Recipe.swift
    ├── Services/
    │   ├── AAEEncoder.swift                   # Đóng gói/giải mã com.apple.photo v1.4 (.aae)
    │   ├── RecipePasteboardManager.swift      # Quản lý UIPasteboard & kiểm tra UTI thật
    │   ├── CoreImageRenderer.swift            # Render Before/After có cache & chạy nền
    │   ├── SamplePhotoGenerator.swift
    │   └── RecipeStore.swift
    ├── Views/
    │   ├── ExploreView.swift
    │   ├── RecipeCardView.swift
    │   ├── RecipeDetailView.swift
    │   ├── BeforeAfterSliderView.swift
    │   ├── ParameterRowView.swift
    │   ├── CopyToastView.swift
    │   └── RecipeImporterSheet.swift          # Bắt dữ liệu Copy Edits / nhập file .aae
    └── Resources/
        ├── Recipes.json                       # 34 công thức tích hợp sẵn
        ├── Recipes/                           # Thả file .aae/.plist gốc vào đây
        └── Assets.xcassets/
            ├── AppIcon.appiconset/
            ├── SamplePortrait.imageset/
            └── SampleConcert.imageset/
```

---

## Lưu ý kỹ thuật quan trọng về cơ chế "Dán chỉnh sửa" của Apple Photos

Apple không công khai tài liệu chính thức (public API) cho tên UTI và cấu trúc nhị phân chính xác mà nút **Copy Edits / Paste Edits** của ứng dụng Ảnh iOS trao đổi qua `UIPasteboard`, và Apple có thể thay đổi chi tiết nội bộ giữa các bản iOS 16 / 17 / 18.

Do đó, `RecipePasteboardManager` được thiết kế **3 tầng dự phòng thông minh**:
1. **File `.aae` / `.plist` gốc** trong `ToneCopy/Resources/Recipes/` hoặc nhập trực tiếp vào `Documents/CustomRecipes/` (độ tương thích cao nhất).
2. **`customAdjustmentDataBase64`** nhúng thẳng trong `Recipes.json`.
3. **Tự động sinh XML plist `com.apple.photo` v1.4** (`AAEEncoder`) với `adjustmentData` nén chuẩn **raw DEFLATE (RFC 1951)** qua framework `Compression` của Apple.

> **Mẹo quan trọng khi chạy thật trên iPhone:**
> 1. Mở app **Ảnh (Photos)** → chỉnh sửa nhẹ một ảnh → bấm **(•••)** → **Sao chép chỉnh sửa**.
> 2. Mở **ToneCopy** → bấm nút **`(+)`** ở góc trên phải → **Đọc từ Clipboard (Copy Edits)**.
> 3. ToneCopy sẽ tự phát hiện & lưu lại **tên UTI chính xác** mà phiên bản iOS hiện tại của bạn đang dùng (`discoveredUTI`), đồng thời cho phép bạn **lưu luôn công thức thật đó** vào kho cá nhân!

Ngoài ra, nút biểu tượng chữ cạnh nút **Copy công thức** cho phép copy nhanh toàn bộ thông số dạng văn bản thuần để ghi chú hoặc chỉnh tay khi cần.

---

## Tự mở rộng kho công thức bằng file `.aae`

### Cách 1: Nhập trực tiếp trên iPhone (khuyến nghị)
- Sao chép chỉnh sửa từ app Ảnh hoặc lưu file `.aae` vào app **Tệp (Files)**.
- Trong ToneCopy, bấm nút **`(+)`** → chọn **Đọc từ Clipboard** hoặc **Chọn file .aae / .plist** → đặt tên, chọn danh mục và nhấn **Lưu**.

### Cách 2: Đóng gói vĩnh viễn vào IPA bằng script `scripts/extract_aae.py`
Xuất ảnh gốc kèm file sidecar `.aae` từ iPhone sang máy tính (qua AirDrop chọn *Tất cả dữ liệu ảnh* / Image Capture / cáp USB), sau đó chạy:

```bash
# Xem trước JSON trích xuất từ file .aae
python3 scripts/extract_aae.py IMG_1234.AAE --name "Tone Biển Chiều" --category warmFilm

# Copy thẳng file .aae vào ToneCopy/Resources/Recipes/ và tự thêm vào Recipes.json
python3 scripts/extract_aae.py IMG_1234.AAE --name "Khử Tím Fancam 2" --category stageFix --append

# Hoặc nhúng trực tiếp dạng Base64 vào Recipes.json
python3 scripts/extract_aae.py IMG_1234.AAE --name "My Custom Tone" --category korean --embed-base64 --append

# Liệt kê toàn bộ công thức đang có
python3 scripts/extract_aae.py --list
```

Sau khi push lên GitHub, workflow sẽ tự đóng gói thư mục `ToneCopy/Resources/Recipes/` vào bundle ứng dụng.

---

## Build file `ToneCopy.ipa` cho LiveContainer (GitHub Actions)

1. Đẩy toàn bộ thư mục dự án lên một repository GitHub (nhánh `main`).
2. Vào tab **Actions** → chọn workflow **Build Unsigned IPA (LiveContainer)** → bấm **Run workflow** (hoặc tự chạy mỗi khi bạn `git push`).
3. Quy trình trên `macos-latest`:
   - Cài đặt `xcodegen` và kiểm tra tính hợp lệ của `Recipes.json`.
   - Sinh `ToneCopy.xcodeproj` từ `project.yml`.
   - Build bản Release Unsigned (`CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO`).
   - Đóng gói `Payload/ToneCopy.app` thành `ToneCopy.ipa` và upload lên **Artifacts** (`ToneCopy-Unsigned-IPA`).
4. Tải file `.zip` từ Artifacts trên iPhone, giải nén lấy **`ToneCopy.ipa`** rồi cài trực tiếp vào **LiveContainer**.

---

## Build local trên macOS (tùy chọn)

```bash
brew install xcodegen
xcodegen generate --spec project.yml
open ToneCopy.xcodeproj
```

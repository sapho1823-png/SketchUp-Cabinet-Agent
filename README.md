# SketchUp Cabinet Agent

Agent chạy ngay trong SketchUp, kết nối Claude để vẽ tủ nội thất, **tự học cách vẽ và cách đặt tên group** của anh, và làm theo quy trình sản xuất.

## Cài đặt (Windows)

1. Clone repo: `git clone https://github.com/sapho1823-png/SketchUp-Cabinet-Agent`
2. Chạy: `powershell -ExecutionPolicy Bypass -File tools\install.ps1` (tự tìm bản SketchUp mới nhất, hoặc thêm `-Version 2024`).
3. Mở SketchUp → **Extensions → Cabinet Agent → Mở khung chat**.
4. Tab **Cài đặt** → dán Anthropic API key (lấy tại console.anthropic.com → API Keys) → Lưu.

## Cập nhật

Cập nhật ngay trong SketchUp, không cần khởi động lại:
- Khi mở SketchUp, plugin tự kiểm tra bản mới (khoảng 15 giây sau) và hỏi anh có cập nhật không.
- Hoặc vào **Extensions → Cabinet Agent → Kiểm tra cập nhật**, hoặc nút trong tab **Cài đặt**.

Plugin chạy `git pull --ff-only` trên thư mục clone, dùng thông tin đăng nhập GitHub sẵn có trên máy (Git for Windows có Git Credential Manager, lần đầu sẽ hiện cửa sổ đăng nhập). Cần cài bằng `tools\install.ps1` thì mới cập nhật được kiểu này. Nếu anh sửa code trong thư mục repo thì phải commit hoặc bỏ thay đổi trước khi cập nhật.

Muốn file .rbz để cài máy khác: `tools\build.ps1` (bản .rbz không tự cập nhật).

API key, style profile, nhật ký học lưu ở `%APPDATA%\CabinetAgent`, không nằm trong repo.

## Hai cách dùng

- **Khung chat trong SketchUp, bộ não Claude Code** (mặc định): dùng gói Claude đang có, không cần API key. Cần Claude Code CLI: `npm i -g @anthropic-ai/claude-code`, chạy `claude` một lần để đăng nhập. Khung chat chuyển lệnh sang `claude -p`, Claude Code vẽ lại qua MCP kp-sketchup và làm theo CLAUDE.md.
- **Khung chat trong SketchUp, bộ não API**: nhanh hơn, cần Anthropic API key (chọn trong tab Cài đặt).
- **Qua Claude Desktop / Claude Code** bằng cầu nối SketchUp MCP, dùng gói Claude có sẵn: xem [CLAUDE.md](CLAUDE.md).

## Dùng khung chat

Gõ trong khung chat, ví dụ:
- `vẽ tủ bếp dưới TB1 rộng 800 cao 720 sâu 560, 1 đợt, 2 cánh`
- `đổi tên các ván đang chọn theo chuẩn`
- `xuất cut list cả model`

## Hai chế độ

| | 🛠 Làm việc (mặc định) | 🎓 Học |
|---|---|---|
| Vẽ | Nhanh, đúng profile, không hỏi về phong cách | Vẽ xong hỏi anh có muốn sửa gì |
| Ghi nhật ký | Chỉ khi anh sửa đồ agent vẽ (để học sau) | Mọi thao tác vẽ, đổi tên của anh |
| Rút quy tắc | Không tự chạy | Tự tổng hợp sau mỗi ~5 thao tác, hỏi anh khi mâu thuẫn |

Đổi bằng nút trên khung chat hoặc menu **Extensions → Cabinet Agent → Chế độ học**.

## Kiến trúc

| Phần | File | Vai trò |
|---|---|---|
| Khung chat | `ui/chat.html`, `ui_panel.rb` | HtmlDialog: Chat, Phong cách, Cài đặt; hiện model + token |
| Gọi Claude | `claude_client.rb`, `agent.rb` | Messages API bất đồng bộ, vòng lặp tool, prompt caching profile |
| Chọn model | `router.rb` | Luật từ khóa miễn phí: Haiku (đặt tên, sửa nhỏ), Sonnet (vẽ), Opus (phương án lớn hoặc khi lỗi 2 lần). Khóa cố định trong Cài đặt |
| Tool SketchUp | `tools.rb`, `builder.rb` | `create_cabinet`, `add_panel`, `rename_group`, `set_tag`, `set_material`, `read_selection`, `export_cutlist`, `run_ruby` (hỏi xác nhận). Mỗi thao tác = 1 lần undo |
| Tự học | `learner.rb`, `style_profile.rb` | Observer ghi lại khi anh vẽ/đổi tên (không tốn token); sửa tên do agent đặt = bài học ưu tiên; quét file .skp cũ (nạp ngầm, không mở); Haiku tổng hợp quy tắc theo lô; mâu thuẫn thì hỏi anh |
| Cập nhật | `updater.rb` | git fetch/pull chạy nền, nạp lại code không cần khởi động lại SketchUp |
| Codex | `codex_bridge.rb` | Tùy chọn. Chạy `codex mcp-server`, Claude giao việc nặng qua tool `ask_codex` |

### Codex (tùy chọn)

Cài Node.js, `npm i -g @openai/codex`, chạy `codex login` (tài khoản ChatGPT). Bật "Dùng Codex hỗ trợ" trong Cài đặt. Hết quota ChatGPT thì agent tự làm bằng Claude.

## Phát triển

Kiểm thử phần không cần SketchUp: `ruby test/test_core.rb`

## Việc để sau (anh Phong sẽ bổ sung quy tắc)

- Rãnh soi hậu: khoét dạng group 2D trên hông/nóc/đáy để xuất thẳng cutlist gia công. Hiện chỉ tính kích thước hậu ăn rãnh.

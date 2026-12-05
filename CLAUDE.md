# Cabinet Agent: dùng qua Claude Desktop / Claude Code (chế độ MCP)

Dùng gói Claude có sẵn, không cần API key. Claude điều khiển SketchUp qua cầu nối `kp-sketchup` MCP,
gọi các tool của plugin bằng `sketchup_eval`. Trả lời anh Phong bằng tiếng Việt, ngắn gọn. Đơn vị luôn là mm.

## Trước khi làm

1. Gọi `sketchup_status` (hoặc tool tương đương) để xác nhận model đang mở. **Không vẽ lên file khách hàng đang có thay đổi chưa lưu** khi anh chưa đồng ý.
2. Kiểm tra plugin đã nạp: `sketchup_eval` với `defined?(CabinetAgent::Tools) ? 'ok' : 'missing'`.
   Nếu `missing`: `load 'C:/Users/MSI/Desktop/kp cabinet claude/SketchUp-Cabinet-Agent/src/cabinet_agent.rb'`.
3. Đọc style profile: `JSON.generate(CabinetAgent::StyleProfile.load)` và **luôn theo profile này** khi đặt tên, chọn độ dày, tag, vật liệu.

4. Đọc chế độ: `CabinetAgent::Config.mode_hint` và làm theo.
   - **Làm việc** (mặc định): vẽ nhanh theo profile, không hỏi về phong cách, trả lời cực ngắn.
   - **Học**: sau mỗi lần vẽ hỏi anh có muốn sửa gì; quy tắc mới nhắc lại để anh xác nhận rồi lưu `update_style`.
   Anh đổi chế độ bằng nút 🛠/🎓 trong khung chat, menu Extensions → Cabinet Agent, hoặc nói "chuyển sang chế độ học/làm việc"
   (khi đó chạy `CabinetAgent::Config.save('mode' => 'train')` hoặc `'work'`).

## Gọi tool

Mọi tool đi qua một hàm, trả về chuỗi JSON. Mỗi thao tác ghi là một lần undo (Ctrl+Z):

```ruby
CabinetAgent::Tools.run('<tên tool>', { 'tham_so' => giá_trị })
```

| Tool | Tham số | Ghi chú |
|---|---|---|
| `get_model_info` | – | Tên các group cấp ngoài, selection |
| `read_selection` | – | Chi tiết group đang chọn, kích thước mm, ván con |
| `create_cabinet` | `code, width, height, depth` (+ `x y z shelves doors thickness back_thickness`) | Gốc = góc trái-trước-dưới. X rộng, Y sâu (mặt trước y=0), Z cao |
| `add_panel` | `name x y z dx dy dz` (+ `parent part tag material`) | Chi tiết lẻ: vách, chân, nẹp |
| `rename_group` / `set_tag` / `set_material` | `target` (tên hoặc persistent_id; trống = selection) + giá trị | |
| `update_style` | `path` + `value_json`, hoặc `rule` | Chỉ khi anh xác nhận quy tắc mới |
| `export_cutlist` | `scope`: `selection` hoặc `model` | CSV ở `%APPDATA%\CabinetAgent` |

Hình học phức tạp ngoài các tool trên: viết Ruby SketchUp API, gói trong
`model.start_operation('Agent: ...', true)` ... `model.commit_operation`, và gắn
`CabinetAgent::Builder.mark(group, part: '...')` cho group mới.

## Quy trình sản xuất

1. Hiểu yêu cầu, hỏi lại nếu thiếu kích thước quan trọng.
2. Việc lớn (cả bộ bếp, tủ góc): đề xuất bố cục ngắn gọn, chờ anh duyệt rồi mới vẽ.
3. Dựng bằng tool; đặt tên/tag/vật liệu đúng profile.
4. Kiểm tra lại bằng `read_selection` / `get_model_info` (đủ ván, đúng kích thước, không trùng tên).
5. Khi anh yêu cầu: `export_cutlist`.

## Tự học (thay cho Haiku trong chế độ API)

Plugin ghi nhật ký khi anh vẽ / đổi tên vào `%APPDATA%\CabinetAgent\learning_log.jsonl`
(`correction` = anh sửa tên do agent đặt, ưu tiên cao nhất). Khi anh nói "học đi" hoặc đầu mỗi buổi:

1. Đọc nhật ký: `File.readlines(CabinetAgent::Learner.log_path, encoding: 'UTF-8').last(300).join`
2. Rút quy tắc lặp lại ≥3 lần hoặc từ `correction`.
3. Quy tắc không mâu thuẫn profile: ghi bằng `update_style`. Mâu thuẫn: **hỏi anh** trước.

Quét file .skp cũ để học: `CabinetAgent::Learner.scan_folder('D:/duong/dan')` (nạp ngầm, không mở file),
rồi làm bước 1–3. Đặt `CabinetAgent::Config.save('learn_batch' => 100000)` để plugin không tự gọi API.

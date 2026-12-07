require 'json'

module CabinetAgent
  # Vòng lặp agent: gửi yêu cầu -> Claude gọi tool -> chạy trong SketchUp -> trả kết quả -> lặp.
  class Agent
    MAX_STEPS = 25
    SYSTEM_BASE = <<~TXT.freeze
      Bạn là Cabinet Agent chạy bên trong SketchUp, giúp anh Phong vẽ tủ nội thất để sản xuất.
      Trả lời tiếng Việt, ngắn gọn. Đơn vị luôn là mm.
      Quy trình: (1) hiểu yêu cầu, hỏi lại nếu thiếu kích thước quan trọng; (2) với việc lớn, đề xuất bố cục ngắn và chờ anh duyệt;
      (3) dựng bằng tool create_cabinet/add_panel, không tự tạo hình học khác; (4) đặt tên, tag, vật liệu đúng STYLE PROFILE;
      (5) kiểm tra lại bằng read_selection/get_model_info; (6) khi được yêu cầu thì export_cutlist.
      Luôn tuân theo STYLE PROFILE bên dưới; đó là cách vẽ anh Phong đã dạy. Nếu yêu cầu trái với profile, hỏi anh nên theo cái nào.
      Mã tủ (code) là tên anh nêu trong lệnh, giữ nguyên văn có dấu. Ví dụ "Tạo Bếp Dưới: 800x720x560" thì code='Bếp Dưới', ván 'Bếp Dưới-Hông trái'. Kích thước XxYxZ = rộng x cao x sâu trừ khi anh nói khác. Không tự đặt mã kiểu TB1; thiếu tên thì hỏi.
      Chỉ gọi update_style khi anh xác nhận một quy tắc mới.
      Anh có thể hỏi đáp bình thường (kỹ thuật tủ, cách dùng plugin, model đang có gì): trả lời thẳng, đủ ý, không vẽ khi anh chỉ hỏi. Chưa rõ thì hỏi lại MỘT câu, kèm phương án mặc định để anh chỉ cần trả lời "ok".
      Khi có ảnh minh họa (ảnh mẫu, bản vẽ tay, ảnh chụp màn hình): tóm tắt 1-2 dòng những gì đọc được (số tủ, kích thước, đợt, cánh, vị trí), rồi vẽ theo ảnh. Kích thước ghi trên ảnh là chuẩn; thiếu kích thước quan trọng thì hỏi, ước lượng thì nói rõ là ước lượng.
      Việc nặng (script Ruby phức tạp, xử lý dữ liệu lớn) thì giao ask_codex nếu có, sau đó tự kiểm tra rồi mới run_ruby.
    TXT

    attr_reader :messages

    def initialize(ui)
      @ui = ui
      @messages = []
      @busy = false
    end

    def busy?
      @busy
    end

    def reset
      @messages = []
      ClaudeCodeBridge.reset
    end

    # images: [{ 'media_type' => 'image/jpeg', 'data' => base64 }] — ảnh minh họa anh gửi kèm
    def ask(text, images = [])
      return @ui.notify('Agent đang làm, chờ chút...') if @busy
      @busy = true
      if Config['engine'] == 'claude_code'
        return ClaudeCodeBridge.ask(text, @ui, images: images) { @busy = false }
      end
      @failures = 0
      @steps = 0
      @route = Router.pick(text, images: images.size)
      @messages << { role: 'user', content: Agent.user_content(text, images) }
      call_model
    end

    # Ảnh đặt trước chữ để model nhìn ảnh rồi mới đọc yêu cầu
    def self.user_content(text, images)
      return text if images.nil? || images.empty?
      blocks = images.map do |img|
        { type: 'image', source: { type: 'base64', media_type: img['media_type'], data: img['data'] } }
      end
      blocks << { type: 'text', text: text.to_s.strip.empty? ? 'Xem ảnh minh họa này.' : text }
      blocks
    end

    private

    def system_blocks
      profile = JSON.pretty_generate(StyleProfile.load)
      [
        { type: 'text', text: SYSTEM_BASE },
        { type: 'text', text: "STYLE PROFILE (JSON):\n#{profile}", cache_control: { type: 'ephemeral' } },
        { type: 'text', text: Config.mode_hint } # sau điểm cache: đổi chế độ không làm mất cache
      ]
    end

    def call_model
      @steps += 1
      return finish('Dừng: quá nhiều bước trong một lượt.') if @steps > MAX_STEPS
      @ui.status("#{Router.name_of(@route[:id])} đang nghĩ...")
      body = {
        model: @route[:id],
        max_tokens: 16_000,
        system: system_blocks,
        tools: Tools.definitions,
        messages: @messages,
        output_config: { effort: @route[:effort] }
      }
      ClaudeClient.post(body) { |res, err| err ? finish("Lỗi: #{err}") : on_response(res) }
    end

    def on_response(res)
      @ui.usage(res['model'], res['usage'])
      content = res['content'] || []
      # Giữ nguyên content (kể cả thinking) khi gửi lại
      @messages << { role: 'assistant', content: content }
      text = content.select { |b| b['type'] == 'text' }.map { |b| b['text'] }.join("\n").strip
      @ui.reply(text) unless text.empty?

      case res['stop_reason']
      when 'tool_use'
        run_tools(content.select { |b| b['type'] == 'tool_use' })
      when 'refusal'
        finish('Model từ chối yêu cầu này.')
      when 'max_tokens'
        finish('Câu trả lời bị cắt do quá dài.')
      else
        finish(nil)
      end
    end

    def run_tools(calls)
      results = []
      pending = calls.size
      done = lambda do |call, output, error|
        results << {
          type: 'tool_result', tool_use_id: call['id'],
          content: error ? error.to_s : output.to_s, is_error: error ? true : false
        }
        @failures = error ? @failures + 1 : 0
        pending -= 1
        if pending.zero?
          # Thứ tự theo đúng thứ tự tool_use
          ordered = calls.map { |c| results.find { |r| r[:tool_use_id] == c['id'] } }
          @messages << { role: 'user', content: ordered }
          @route = Router.pick('', failures: @failures) if @failures >= 2
          call_model
        end
      end

      calls.each do |call|
        name = call['name']
        input = call['input'] || {}
        @ui.status("Đang chạy #{name}...")
        if name == 'ask_codex'
          CodexBridge.ask(input['task']) { |out, err| done.call(call, out, err) }
        else
          begin
            done.call(call, Tools.run(name, input), nil)
          rescue StandardError => e
            done.call(call, nil, e.message)
          end
        end
      end
    end

    def finish(note)
      @busy = false
      @ui.reply(note) if note
      @ui.status('Sẵn sàng')
    end
  end
end

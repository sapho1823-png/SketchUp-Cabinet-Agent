require 'json'
require 'fileutils'

module CabinetAgent
  # Lưu cấu hình và dữ liệu học trên máy (không đẩy lên git).
  # Windows: %APPDATA%\CabinetAgent
  module Config
    DEFAULTS = {
      'api_key' => '',
      'mode' => 'work',              # work (làm việc) | train (học)
      'engine' => 'claude_code',     # claude_code (gói Claude, không cần key) | api
      'claude_command' => 'claude',
      'claude_cwd' => '',            # trống = thư mục chứa repo
      'claude_allowed_tools' => 'mcp__kp-sketchup',
      'model_lock' => 'auto',        # auto | haiku | sonnet | opus
      'codex_enabled' => false,
      'codex_command' => 'codex',    # đường dẫn codex CLI
      'learn_enabled' => true,
      'learn_batch' => 20,           # số sự kiện trước khi tổng hợp quy tắc
      'auto_update_check' => true    # tự kiểm tra bản mới khi mở SketchUp
    }.freeze

    module_function

    def data_dir
      base = ENV['APPDATA'] || File.join(Dir.home, '.config')
      dir = File.join(base, 'CabinetAgent')
      FileUtils.mkdir_p(dir)
      dir
    end

    def path(name)
      File.join(data_dir, name)
    end

    def load
      @cache ||= begin
        raw = File.exist?(path('config.json')) ? JSON.parse(File.read(path('config.json'), encoding: 'UTF-8')) : {}
        DEFAULTS.merge(raw)
      rescue JSON::ParserError
        DEFAULTS.dup
      end
    end

    def [](key)
      key = key.to_s
      return ENV['ANTHROPIC_API_KEY'] if key == 'api_key' && load['api_key'].to_s.empty? && ENV['ANTHROPIC_API_KEY']
      load[key]
    end

    def save(values)
      cfg = load.merge(values.transform_keys(&:to_s))
      File.write(path('config.json'), JSON.pretty_generate(cfg), encoding: 'UTF-8')
      @cache = cfg
    end

    def train?
      self['mode'] == 'train'
    end

    # Gợi ý thêm vào prompt theo chế độ
    def mode_hint
      if train?
        'CHẾ ĐỘ HỌC: anh Phong đang dạy agent. Sau mỗi lần vẽ, hỏi ngắn anh có muốn sửa tên, độ dày, tag, vật liệu không. ' \
          'Khi anh sửa hoặc nêu quy tắc mới, nhắc lại quy tắc để anh xác nhận rồi lưu bằng update_style (chế độ MCP: CabinetAgent::Tools.run(\'update_style\', ...)). ' \
          'Khi anh nói "học đi", đọc nhật ký học và đề xuất quy tắc.'
      else
        'CHẾ ĐỘ LÀM VIỆC: vẽ nhanh theo đúng STYLE PROFILE, không hỏi về phong cách, không đề xuất quy tắc mới. ' \
          'Chỉ hỏi khi thiếu kích thước bắt buộc. Trả lời cực ngắn.'
      end
    end

    # Bản an toàn để gửi lên giao diện: che API key
    def public_view
      cfg = load.dup
      key = self['api_key'].to_s
      cfg['api_key'] = key.empty? ? '' : "••••#{key[-4..]}"
      cfg
    end
  end
end

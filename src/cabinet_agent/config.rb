require 'json'
require 'fileutils'

module CabinetAgent
  # Lưu cấu hình và dữ liệu học trên máy (không đẩy lên git).
  # Windows: %APPDATA%\CabinetAgent
  module Config
    DEFAULTS = {
      'api_key' => '',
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

    # Bản an toàn để gửi lên giao diện: che API key
    def public_view
      cfg = load.dup
      key = self['api_key'].to_s
      cfg['api_key'] = key.empty? ? '' : "••••#{key[-4..]}"
      cfg
    end
  end
end

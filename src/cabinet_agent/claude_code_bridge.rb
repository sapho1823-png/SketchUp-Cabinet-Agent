require 'json'
require 'open3'

module CabinetAgent
  # Chế độ Claude Code: chuyển lệnh trong khung chat sang Claude Code CLI trên máy (`claude -p`),
  # dùng gói Claude đang đăng nhập (không cần API key). Claude Code vẽ lại vào SketchUp qua MCP kp-sketchup.
  module ClaudeCodeBridge
    TIMEOUT = 600 # giây cho một lệnh

    @job ||= nil
    @session_id ||= nil
    @timer ||= nil

    module_function

    def busy?
      !@job.nil?
    end

    def reset
      @session_id = nil
    end

    # Tìm Claude Code CLI: cấu hình > bản cài native (~/.local/bin) > npm (claude.cmd) > PATH
    def command
      cmd = Config['claude_command'].to_s
      return cmd unless cmd.empty? || cmd == 'claude'
      win = Sketchup.platform == :platform_win
      native = File.join(Dir.home, '.local', 'bin', win ? 'claude.exe' : 'claude')
      return native if File.exist?(native)
      if win && ENV['APPDATA']
        npm = File.join(ENV['APPDATA'], 'npm', 'claude.cmd')
        return npm if File.exist?(npm)
      end
      win ? 'claude.cmd' : 'claude'
    end

    def workdir
      dir = Config['claude_cwd'].to_s
      return dir if !dir.empty? && File.directory?(dir)
      repo = Updater.repo_dir
      repo ? File.dirname(repo) : Config.data_dir
    end

    def system_hint
      md = Updater.repo_dir && File.join(Updater.repo_dir, 'CLAUDE.md')
      base = 'Lệnh này gửi từ khung chat Cabinet Agent bên trong SketchUp. Plugin đã nạp sẵn, model đang mở là model anh Phong đang làm. Trả lời rất ngắn bằng tiếng Việt.'
      base = "#{base}\n#{Config.mode_hint}"
      md && File.exist?(md) ? "#{base}\n\n#{File.read(md, encoding: 'UTF-8')}" : base
    end

    # ui: UIPanel (reply/status/notify). Block gọi khi xong.
    def ask(text, ui, &done)
      return ui.notify('Claude Code đang làm lệnh trước, chờ chút...') if busy?
      args = [command, '-p', '--output-format', 'stream-json', '--verbose',
              '--allowedTools', Config['claude_allowed_tools'].to_s,
              '--append-system-prompt', system_hint]
      args += ['--resume', @session_id] if @session_id
      stdin, stdout, stderr, thr = Open3.popen3(*args, chdir: workdir)
      stdin.write(text)
      stdin.close
      job = { lines: Queue.new, err: +'', thr: thr, at: Time.now, ui: ui, done: done }
      Thread.new { stdout.each_line { |l| job[:lines] << l } }
      Thread.new { stderr.each_line { |l| job[:err] << l } }
      @job = job
      ui.status('Claude Code đang làm...')
      @timer ||= UI.start_timer(0.3, true) { pump }
    rescue StandardError => e
      @job = nil
      ui.notify("Không chạy được Claude Code (#{command}): #{e.message}. Cài: npm i -g @anthropic-ai/claude-code, rồi chạy `claude` để đăng nhập.")
      done&.call
    end

    def pump
      job = @job
      return stop_timer unless job
      until job[:lines].empty?
        line = job[:lines].pop(true) rescue break
        handle(JSON.parse(line), job[:ui]) rescue nil
      end
      finished = !job[:thr].alive? && job[:lines].empty?
      timed_out = Time.now - job[:at] > TIMEOUT
      return unless finished || timed_out
      Process.kill('KILL', job[:thr].pid) rescue nil if timed_out
      job[:ui].notify('Claude Code quá thời gian chờ.') if timed_out
      if !timed_out && !job[:thr].value.success? && !job[:err].strip.empty?
        job[:ui].notify("Claude Code lỗi: #{job[:err].strip[0, 500]}")
      end
      @job = nil
      job[:ui].status('Sẵn sàng')
      job[:done]&.call
    end

    def handle(msg, ui)
      case msg['type']
      when 'assistant'
        (msg.dig('message', 'content') || []).each do |b|
          if b['type'] == 'text' && !b['text'].to_s.strip.empty?
            ui.reply(b['text'].strip)
          elsif b['type'] == 'tool_use'
            ui.status("Đang chạy #{b['name'].to_s.split('__').last}...")
          end
        end
      when 'result'
        @session_id = msg['session_id'] if msg['session_id']
        ui.usage('claude-code', msg['usage']) if msg['usage']
        ui.notify(msg['result'].to_s) if msg['is_error']
      end
    end

    def stop_timer
      UI.stop_timer(@timer) if @timer
      @timer = nil
    end
  end
end

require 'json'
require 'open3'
require 'tmpdir'

module CabinetAgent
  # Cầu nối tới Codex CLI: mỗi việc chạy `codex exec` (đọc prompt từ stdin), chạy nền, trả kết quả qua timer.
  # Codex dùng tài khoản ChatGPT của anh (`codex login` một lần), không tốn token Claude.
  # (codex >= 0.17x đã bỏ lệnh `mcp-server`, nên không dùng MCP stdio nữa.)
  module CodexBridge
    TIMEOUT = 300 # giây

    @jobs ||= []
    @timer ||= nil

    module_function

    # Đường dẫn codex: cấu hình, hoặc tự tìm bản npm trên Windows
    def command
      cmd = Config['codex_command'].to_s
      cmd = 'codex' if cmd.empty?
      return cmd if cmd.include?('/') || cmd.include?('\\')
      if Gem.win_platform?
        npm = File.join(ENV['APPDATA'].to_s, 'npm', 'codex.cmd')
        return npm if File.exist?(npm)
      end
      cmd
    end

    def running?
      @jobs.any?
    end

    # Gửi một việc cho Codex. Block nhận (text, error)
    def ask(task, &cb)
      prompt = "#{task}\n\nTrả lời ngắn gọn bằng tiếng Việt. Nếu viết code Ruby cho SketchUp, chỉ trả code trong một khối ```ruby```."
      out_file = File.join(Dir.tmpdir, "cabinet_codex_#{Time.now.to_i}_#{rand(1_000_000)}.txt")
      args = [command, 'exec', '--skip-git-repo-check', '--sandbox', 'read-only',
              '-C', Config.data_dir, '--output-last-message', out_file, '-']
      job = { cb: cb, at: Time.now, out_file: out_file, done: false, err: nil }
      job[:thr] = Thread.new do
        _o, e, st = Open3.capture3(*args, stdin_data: prompt)
        job[:err] = "codex thoát lỗi #{st.exitstatus}: #{e.to_s.lines.last(3).join.strip}" unless st.success?
      rescue StandardError => ex
        job[:err] = "Không chạy được Codex (#{command}): #{ex.message}. Cài `npm i -g @openai/codex` rồi `codex login`."
      ensure
        job[:done] = true
      end
      @jobs << job
      @timer ||= UI.start_timer(0.5, true) { pump }
    rescue StandardError => e
      cb.call(nil, e.message)
    end

    def pump
      @jobs.dup.each do |job|
        if job[:done]
          @jobs.delete(job)
          text = File.exist?(job[:out_file]) ? File.read(job[:out_file], encoding: 'UTF-8') : ''
          File.delete(job[:out_file]) rescue nil
          if job[:err] && text.strip.empty?
            job[:cb]&.call(nil, "#{job[:err]}. Gợi ý: có thể đã hết quota ChatGPT, hãy tự làm bằng model hiện tại.")
          else
            job[:cb]&.call(text[0, 12_000], nil)
          end
        elsif Time.now - job[:at] > TIMEOUT
          @jobs.delete(job)
          job[:thr]&.kill
          job[:cb]&.call(nil, 'Codex quá thời gian chờ')
        end
      end
      return unless @jobs.empty? && @timer
      UI.stop_timer(@timer)
      @timer = nil
    end

    def stop
      @jobs.each { |j| j[:thr]&.kill }
      @jobs.clear
      UI.stop_timer(@timer) if @timer
      @timer = nil
    end
  end
end

require 'json'
require 'open3'

module CabinetAgent
  # Cầu nối tới Codex qua MCP (stdio): chạy `codex mcp-server`, gọi tool "codex".
  # Codex dùng tài khoản ChatGPT của anh (chạy `codex login` một lần), không tốn token Claude.
  module CodexBridge
    TIMEOUT = 180 # giây

    @thr ||= nil # giữ trạng thái khi nạp lại code
    @queue ||= Queue.new
    @callbacks ||= {}
    @next_id ||= 1
    @timer ||= nil

    module_function

    def running?
      @thr&.alive?
    end

    def start
      return true if running?
      cmd = Config['codex_command'].to_s
      @stdin, @stdout, @stderr, @thr = Open3.popen3(cmd, 'mcp-server')
      @stdin.sync = true
      # Luồng đọc: đẩy từng dòng JSON vào queue, luồng chính lấy ra bằng timer
      Thread.new do
        while (line = @stdout.gets)
          @queue << line
        end
      end
      Thread.new { @stderr.each_line { |_| } } # xả stderr để không bị nghẽn
      @timer = UI.start_timer(0.2, true) { pump }
      rpc('initialize', {
            protocolVersion: '2025-06-18', capabilities: {},
            clientInfo: { name: 'cabinet-agent', version: CabinetAgent::VERSION }
          }) { |_r, _e| notify('notifications/initialized') }
      true
    rescue StandardError => e
      @thr = nil
      raise "Không chạy được Codex (#{cmd} mcp-server): #{e.message}. Cài Node.js, `npm i -g @openai/codex`, rồi `codex login`."
    end

    def stop
      @stdin&.close
      UI.stop_timer(@timer) if @timer
      @thr = nil
    end

    # Gửi một việc cho Codex. Block nhận (text, error)
    def ask(task, &cb)
      start
      args = {
        prompt: "#{task}\n\nTrả lời ngắn gọn bằng tiếng Việt. Nếu viết code Ruby cho SketchUp, chỉ trả code trong một khối ```ruby```.",
        sandbox: 'read-only',
        'approval-policy' => 'never',
        cwd: Config.data_dir
      }
      rpc('tools/call', { name: 'codex', arguments: args }) do |res, err|
        if err
          cb.call(nil, "Codex lỗi: #{err}. Gợi ý: có thể đã hết quota ChatGPT, hãy tự làm bằng model hiện tại.")
        else
          text = (res['content'] || []).select { |c| c['type'] == 'text' }.map { |c| c['text'] }.join("\n")
          cb.call(text[0, 12_000], nil)
        end
      end
    rescue StandardError => e
      cb.call(nil, e.message)
    end

    def rpc(method, params, &cb)
      id = @next_id
      @next_id += 1
      @callbacks[id] = { cb: cb, at: Time.now }
      write(jsonrpc: '2.0', id: id, method: method, params: params)
    end

    def notify(method)
      write(jsonrpc: '2.0', method: method)
    end

    def write(msg)
      @stdin.puts(JSON.generate(msg))
    end

    def pump
      until @queue.empty?
        line = @queue.pop(true) rescue break
        msg = JSON.parse(line) rescue next
        next unless msg['id'] && (entry = @callbacks.delete(msg['id']))
        if msg['error']
          entry[:cb]&.call(nil, msg['error']['message'])
        else
          entry[:cb]&.call(msg['result'] || {}, nil)
        end
      end
      expired = @callbacks.select { |_, e| Time.now - e[:at] > TIMEOUT }
      expired.each do |id, entry|
        @callbacks.delete(id)
        entry[:cb]&.call(nil, 'Codex quá thời gian chờ')
      end
      stop if !running? && @thr
    end
  end
end

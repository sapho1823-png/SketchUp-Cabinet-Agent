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

    BUILTIN_OFF = %w[Bash Edit Write MultiEdit Read Glob Grep WebFetch WebSearch NotebookEdit Task Agent TodoWrite].join(',').freeze

    # Hướng dẫn gọn (thay cho cả CLAUDE.md) để giảm token mỗi lượt
    def system_hint
      <<~TXT
        Bạn là Cabinet Agent, nhận lệnh từ khung chat bên trong SketchUp của anh Phong. Trả lời tiếng Việt, cực ngắn. Đơn vị mm.
        Mã tủ (code) là tên anh nêu trong lệnh, giữ nguyên văn có dấu. Ví dụ "Tạo Bếp Dưới: 800x720x560" thì code='Bếp Dưới', ván 'Bếp Dưới-Hông trái'. Kích thước XxYxZ = rộng x cao x sâu trừ khi anh nói khác. Không tự đặt mã kiểu TB1; thiếu tên thì hỏi.
        Plugin đã nạp sẵn, model đang mở là model anh đang làm. KHÔNG gọi sketchup_status, không kiểm tra plugin, không đọc file.
        Gọi thẳng mcp__kp-sketchup__sketchup_eval, gộp mọi việc của một lệnh vào MỘT lần eval:
          CabinetAgent::Tools.batch([['create_cabinet', {'code'=>'TB1','width'=>800,'height'=>720,'depth'=>560,'shelves'=>1,'doors'=>2}], ...])
        Hậu: "hậu 17" -> back_thickness=>17; "lọt lòng" -> back_mount=>'inset', "soi rãnh" -> 'groove', "áp sau" -> 'overlay'; không nói thì để trống (profile tự chọn).
        Nắp/đáy: "nắp phủ hông" -> top_joint=>'overlay', "đáy phủ hông" -> bottom_joint=>'overlay'; "len chân 80" -> plinth=>80, "không len chân" -> plinth=>0; "nắp đáy lùi 20" -> setback=>20. Không nói thì để trống.
        Vẽ xong dãy nhiều tủ sát nhau có len chân thì gọi thêm add_outer_plinth(targets: [tên các tủ]) trong cùng batch. "len chân lùi 50" -> plinth_recess=>50.
        "len nóc" -> top_rail=>true (cao 50, chỉ len nóc trước), "len nóc 80" -> top_rail=>80, "len nóc trước sau" -> top_rail_parts=>['front','back'], "len nóc lùi 30" -> top_rail_recess=>30. Dãy nhiều tủ có len nóc thì gọi thêm add_outer_top_rail(targets).
        Đợt: "đợt lùi 20" -> shelf_setback=>20; "đợt cách đáy 300, 400" -> shelf_gaps=>[300,400] (khoảng hở); đợt >= 600 tự có nẹp đợt.
        Tool: add_outer_plinth(targets); add_outer_top_rail(targets); create_cabinet(code,width,height,depth,x,y,z,shelves,doors,thickness,back_thickness,back_mount,top_joint,bottom_joint,plinth,plinth_recess,setback,top_rail,top_rail_parts,top_rail_recess,shelf_setback,shelf_gaps,replace) — tạo ĐỦ ván, kết quả đã có kích thước, không add_panel lại, không đọc lại; trùng mã thì hỏi anh hoặc replace=>true khi anh bảo vẽ lại;
        add_panel(name,x,y,z,dx,dy,dz,parent,part,tag,material); rename_group/set_tag/set_material(target,...); read_selection; get_model_info;
        update_style(path,value_json | rule); export_cutlist(scope). Trục: X rộng, Y sâu (mặt trước y=0), Z cao, gốc góc trái-trước-dưới.
        Kích thước tủ là phủ bì (tính cả cánh). Bỏ trống x thì tủ tự đặt sát bên phải tủ cuối cùng; chỉ truyền x khi anh nêu vị trí.
        #{Config.mode_hint}
        STYLE PROFILE: #{JSON.generate(StyleProfile.load)}
      TXT
    end

    # Chọn model theo lệnh: chế độ Làm việc dùng Haiku cho lệnh thường, Sonnet cho việc lớn
    def model_for(text)
      pick = Router.name_of(Router.pick(text)[:id])
      return pick if Config['model_lock'].to_s != 'auto'
      if Config.train?
        pick == 'haiku' ? 'sonnet' : pick
      else
        pick == 'opus' ? 'sonnet' : 'haiku'
      end
    end

    # ui: UIPanel (reply/status/notify). Block gọi khi xong.
    def ask(text, ui, &done)
      return ui.notify('Claude Code đang làm lệnh trước, chờ chút...') if busy?
      model = model_for(text)
      args = [command, '-p', '--output-format', 'stream-json', '--verbose',
              '--model', model,
              '--allowedTools', Config['claude_allowed_tools'].to_s,
              '--disallowedTools', BUILTIN_OFF,
              '--append-system-prompt', system_hint]
      args += ['--resume', @session_id] if @session_id
      stdin, stdout, stderr, thr = Open3.popen3(*args, chdir: workdir)
      stdin.write(text)
      stdin.close
      job = { lines: Queue.new, err: +'', thr: thr, at: Time.now, ui: ui, done: done }
      Thread.new { stdout.each_line { |l| job[:lines] << l } }
      Thread.new { stderr.each_line { |l| job[:err] << l } }
      @job = job
      ui.status("Claude Code (#{model}) đang làm...")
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
        ui.usage("claude-code #{msg['total_cost_usd'] ? format('~$%.3f', msg['total_cost_usd']) : ''}", msg['usage']) if msg['usage']
        ui.notify(msg['result'].to_s) if msg['is_error']
      end
    end

    def stop_timer
      UI.stop_timer(@timer) if @timer
      @timer = nil
    end
  end
end

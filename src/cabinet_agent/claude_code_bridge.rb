require 'json'
require 'fileutils'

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
        Anh có thể hỏi đáp bình thường (kỹ thuật tủ, cách dùng plugin, model đang có gì): trả lời thẳng, đủ ý, không vẽ khi anh chỉ hỏi. Chưa rõ thì hỏi lại MỘT câu kèm phương án mặc định để anh chỉ cần trả lời "ok".
        Có ảnh minh họa (ảnh mẫu, vẽ tay, chụp màn hình): tóm tắt 1-2 dòng điều đọc được (số tủ, kích thước, đợt, cánh, vị trí) rồi vẽ theo ảnh. Số ghi trên ảnh là chuẩn; thiếu kích thước quan trọng thì hỏi, ước lượng thì nói rõ.
        Plugin đã nạp sẵn, model đang mở là model anh đang làm. KHÔNG gọi sketchup_status, không kiểm tra plugin, không đọc file.
        Gọi thẳng mcp__kp-sketchup__sketchup_eval, gộp mọi việc của một lệnh vào MỘT lần eval:
          CabinetAgent::Tools.batch([['create_cabinet', {'code'=>'TB1','width'=>800,'height'=>720,'depth'=>560,'shelves'=>1,'doors'=>2}], ...])
        Hậu: "hậu 17" -> back_thickness=>17; "lọt lòng" -> back_mount=>'inset', "soi rãnh" -> 'groove', "áp sau" -> 'overlay'; không nói thì để trống (profile tự chọn).
        Nắp/đáy: "nắp phủ hông" -> top_joint=>'overlay', "đáy phủ hông" -> bottom_joint=>'overlay'; "len chân 80" -> plinth=>80, "không len chân" -> plinth=>0; "nắp đáy lùi 20" -> setback=>20. Không nói thì để trống.
        Vẽ xong dãy nhiều tủ sát nhau có len chân thì gọi thêm add_outer_plinth(targets: [tên các tủ]) trong cùng batch. "len chân lùi 50" -> plinth_recess=>50.
        "len nóc" -> top_rail=>true (cao 50, chỉ len nóc trước), "len nóc 80" -> top_rail=>80, "len nóc trước sau" -> top_rail_parts=>['front','back'], "len nóc lùi 30" -> top_rail_recess=>30. Dãy nhiều tủ có len nóc thì gọi thêm add_outer_top_rail(targets).
        Đợt: "đợt lùi 20" -> shelf_setback=>20; "đợt cách đáy 300, 400" -> shelf_gaps=>[300,400] (khoảng hở); đợt >= 600 tự có nẹp đợt.
        Vách: "2 vách" -> dividers=>2; "vách cách hông trái 400, 500" -> divider_gaps=>[400,500]; "vách kép" -> divider_double=>true (hoặc [số vách]); "đợt xuyên vách" -> shelf_through=>true; shelves = số đợt MỖI khoang, khác nhau thì shelves_per_bay; doors = tổng cánh.
        Tầng (vách ngang): "2 tầng" -> tiers=>2; "tầng cách đáy 800" -> tier_gaps=>[800]; "tầng kép" -> tier_double=>true; số đợt mỗi tầng khác nhau -> shelves_per_tier; khoang tách bởi vách kép có tầng riêng -> tiers_per_bay / tier_gaps_per_bay.
        Tool: add_outer_plinth(targets); add_outer_top_rail(targets); create_cabinet(code,width,height,depth,x,y,z,shelves,doors,thickness,back_thickness,back_mount,top_joint,bottom_joint,plinth,plinth_recess,setback,top_rail,top_rail_parts,top_rail_recess,shelf_setback,shelf_gaps,dividers,divider_gaps,divider_double,doors_per_bay,shelves_per_bay,shelf_through,tiers,tier_gaps,shelves_per_tier,replace) — tạo ĐỦ ván, kết quả đã có kích thước, không add_panel lại, không đọc lại; trùng mã thì hỏi anh hoặc replace=>true khi anh bảo vẽ lại;
        add_panel(name,x,y,z,dx,dy,dz,parent,part,tag,material); rename_group/set_tag/set_material(target,...); read_selection; get_model_info;
        update_style(path,value_json | rule); export_cutlist(scope). Trục: X rộng, Y sâu (mặt trước y=0), Z cao, gốc góc trái-trước-dưới.
        Kích thước tủ là phủ bì (tính cả cánh). Bỏ trống x thì tủ tự đặt sát bên phải tủ cuối cùng; chỉ truyền x khi anh nêu vị trí.
        #{Config.mode_hint}
        STYLE PROFILE: #{JSON.generate(StyleProfile.load)}
      TXT
    end

    # Chọn model theo lệnh: chế độ Làm việc dùng Haiku cho lệnh thường, Sonnet cho việc lớn
    def model_for(text, images: 0)
      pick = Router.name_of(Router.pick(text, images: images)[:id])
      return pick if Config['model_lock'].to_s != 'auto'
      return (pick == 'haiku' ? 'sonnet' : pick) if Config.train? || images.to_i.positive? # đọc ảnh để vẽ cần Sonnet
      pick == 'opus' ? 'sonnet' : 'haiku'
    end

    # Một dòng stream-json gửi qua stdin: chữ + ảnh (base64) trong cùng một tin
    def input_line(text, images)
      content = Agent.user_content(text, images)
      content = [{ type: 'text', text: content }] if content.is_a?(String)
      JSON.generate(type: 'user', message: { role: 'user', content: content }) + "\n"
    end

    # SketchUp trên Windows không đọc được stdout của tiến trình con qua pipe (Open3 luôn trả rỗng),
    # nên chạy Claude Code ẩn qua cmd.exe, đưa vào/lấy ra bằng file trong %APPDATA%\CabinetAgent\cc_job.
    def job_dir
      dir = File.join(Config.data_dir, 'cc_job')
      FileUtils.mkdir_p(dir)
      dir
    end

    def win(path)
      path.tr('/', '\\')
    end

    # Chạy dòng lệnh cmd ẩn cửa sổ, không chờ
    def run_hidden(cmdline, cwd)
      if Sketchup.platform == :platform_win
        require 'win32ole'
        WIN32OLE.codepage = WIN32OLE::CP_UTF8
        sh = WIN32OLE.new('WScript.Shell')
        sh.CurrentDirectory = win(cwd)
        sh.Run(%(cmd.exe /s /c "#{cmdline}"), 0, false)
      else
        Process.detach(Process.spawn('/bin/sh', '-c', cmdline, chdir: cwd))
      end
    end

    # ui: UIPanel (reply/status/notify). Block gọi khi xong.
    def ask(text, ui, images: [], &done)
      return ui.notify('Claude Code đang làm lệnh trước, chờ chút...') if busy?
      images ||= []
      model = model_for(text, images: images.size)
      id = "#{Time.now.strftime('%H%M%S')}#{rand(1000)}"
      dir = job_dir
      Dir.children(dir).each { |n| File.delete(File.join(dir, n)) rescue nil } # dọn lệnh cũ
      f = %w[in prompt out err done].to_h { |k| [k.to_sym, File.join(dir, "#{id}.#{k}")] }
      File.binwrite(f[:in], input_line(text, images))
      File.write(f[:prompt], system_hint, encoding: 'UTF-8')
      args = ['-p', '--input-format', 'stream-json', '--output-format', 'stream-json', '--verbose',
              '--model', model,
              '--allowedTools', Config['claude_allowed_tools'].to_s,
              '--disallowedTools', BUILTIN_OFF,
              '--append-system-prompt-file', win(f[:prompt])]
      args += ['--resume', @session_id] if @session_id
      q = ->(x) { %("#{x}") }
      cmdline = "#{q.(win(command))} #{args.map(&q).join(' ')} < #{q.(win(f[:in]))} > #{q.(win(f[:out]))} 2> #{q.(win(f[:err]))}" \
                " & echo done> #{q.(win(f[:done]))}"
      run_hidden(cmdline, workdir)
      @job = { files: f, pos: 0, buf: +'', at: Time.now, ui: ui, done: done, id: id, got_result: false }
      ui.status("Claude Code (#{model}) đang làm...")
      @timer ||= UI.start_timer(0.4, true) { pump }
    rescue StandardError => e
      @job = nil
      ui.notify("Không chạy được Claude Code (#{command}): #{e.message}. Cài: npm i -g @anthropic-ai/claude-code, rồi chạy `claude` để đăng nhập.")
      done&.call
    end

    # Đọc phần mới của file kết quả, xử lý từng dòng JSON đã đủ
    def read_new(job)
      out = job[:files][:out]
      return unless File.exist?(out)
      size = File.size(out)
      return if size <= job[:pos]
      chunk = File.open(out, 'rb') { |io| io.seek(job[:pos]); io.read(size - job[:pos]) }
      job[:pos] = size
      job[:buf] << chunk
      while (i = job[:buf].index("\n"))
        line = job[:buf].slice!(0..i).force_encoding('UTF-8').strip
        next if line.empty?
        msg = JSON.parse(line) rescue next
        job[:got_result] = true if msg['type'] == 'result'
        handle(msg, job[:ui]) rescue nil
      end
    end

    def pump
      job = @job
      return stop_timer unless job
      finished = File.exist?(job[:files][:done])
      read_new(job)
      timed_out = Time.now - job[:at] > TIMEOUT
      return unless finished || timed_out
      if timed_out && !finished
        kill(job[:id])
        job[:ui].notify('Claude Code quá thời gian chờ.')
      elsif !job[:got_result]
        err = File.exist?(job[:files][:err]) ? File.binread(job[:files][:err]).force_encoding('UTF-8').scrub.strip : ''
        job[:ui].notify(err.empty? ? 'Claude Code không trả lời (kiểm tra đã đăng nhập: chạy `claude` trong terminal).' : "Claude Code lỗi: #{err[0, 500]}")
      end
      @job = nil
      job[:ui].status('Sẵn sàng')
      job[:done]&.call
    end

    # Dừng tiến trình Claude Code của lệnh đang chạy (tìm theo mã lệnh trong dòng lệnh)
    def kill(id)
      return unless Sketchup.platform == :platform_win
      ps = "Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like '*#{id}.in*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }"
      run_hidden(%(powershell -NoProfile -Command "#{ps}"), Config.data_dir)
    rescue StandardError
      nil
    end

    def cancel
      return unless @job
      kill(@job[:id])
      job = @job
      @job = nil
      job[:ui].status('Đã dừng')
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

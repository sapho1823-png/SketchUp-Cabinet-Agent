require 'open3'

module CabinetAgent
  # Cập nhật plugin trực tiếp từ git (repo private dùng thông tin đăng nhập git sẵn có trên máy,
  # ví dụ Git Credential Manager). Cần cài bằng tools\install.ps1 (junction tới thư mục clone).
  module Updater
    BRANCH = 'main'.freeze
    # Thứ tự nạp lại code (main.rb không nạp lại để tránh tạo menu/observer trùng)
    RELOAD = %w[config style_profile claude_client router builder tools learner codex_bridge claude_code_bridge agent updater ui_panel].freeze

    @jobs ||= []
    @timer ||= nil

    module_function

    # Thư mục gốc repo: plugin dir là junction -> <repo>/src/cabinet_agent
    def repo_dir
      real = File.realpath(PLUGIN_DIR)
      root = File.expand_path('../..', real)
      File.directory?(File.join(root, '.git')) ? root : nil
    rescue StandardError
      nil
    end

    def available?
      !repo_dir.nil?
    end

    def current_version
      return CabinetAgent::VERSION unless available?
      out, ok = git_sync('rev-parse', '--short', 'HEAD')
      ok ? "#{CabinetAgent::VERSION} (#{out.strip})" : CabinetAgent::VERSION
    end

    # Kiểm tra bản mới. Block nhận (so_commit_moi, danh_sach_thay_doi, loi)
    def check(&cb)
      return cb.call(0, '', not_git_msg) unless available?
      git_async('fetch', '--quiet', 'origin', BRANCH) do |_out, ok, err|
        next cb.call(0, '', "git fetch lỗi: #{err}") unless ok
        count, = git_sync('rev-list', '--count', "HEAD..origin/#{BRANCH}")
        log, = git_sync('log', '--oneline', '-n', '10', "HEAD..origin/#{BRANCH}")
        cb.call(count.to_i, log.strip, nil)
      end
    end

    # Kéo bản mới và nạp lại code. Block nhận (thong_bao, loi)
    def update(&cb)
      return cb.call(nil, not_git_msg) unless available?
      git_async('pull', '--ff-only', 'origin', BRANCH) do |out, ok, err|
        next cb.call(nil, "git pull lỗi: #{err}\nNếu anh có sửa code trong thư mục repo, hãy commit hoặc bỏ thay đổi rồi thử lại.") unless ok
        begin
          reload!
          cb.call("Đã cập nhật lên #{current_version}.\n#{out.strip}", nil)
        rescue StandardError, ScriptError => e
          cb.call(nil, "Đã tải bản mới nhưng nạp lại lỗi: #{e.message}. Hãy khởi động lại SketchUp.")
        end
      end
    end

    def reload!
      verbose = $VERBOSE
      $VERBOSE = nil # bỏ cảnh báo định nghĩa lại hằng
      # Nạp updater.rb trước để lấy danh sách file mới nhất (bản mới có thể thêm file)
      load File.join(PLUGIN_DIR, 'updater.rb')
      Updater::RELOAD.each { |f| load File.join(PLUGIN_DIR, "#{f}.rb") }
    ensure
      $VERBOSE = verbose
    end

    # Hỏi cập nhật qua hộp thoại (dùng cho menu và khi mở SketchUp)
    def check_and_prompt(silent_if_none: false)
      check do |count, log, err|
        if err
          UI.messagebox("Không kiểm tra được bản mới:\n#{err}") unless silent_if_none
        elsif count.zero?
          UI.messagebox("Cabinet Agent đang là bản mới nhất (#{current_version}).") unless silent_if_none
        elsif UI.messagebox("Có #{count} cập nhật mới cho Cabinet Agent:\n\n#{log}\n\nCập nhật ngay?", MB_YESNO) == IDYES
          update do |msg, e|
            UI.messagebox(e || msg)
            UIPanel.push_state rescue nil
          end
        end
      end
    end

    def not_git_msg
      'Plugin không chạy từ thư mục git. Cài lại bằng tools\\install.ps1 để dùng cập nhật từ git.'
    end

    # ---------- Chạy git ----------
    def git_env
      { 'GIT_TERMINAL_PROMPT' => '0' } # không treo chờ nhập mật khẩu trong terminal
    end

    def git_sync(*args)
      out, status = Open3.capture2e(git_env, 'git', '-C', repo_dir, *args)
      [out, status.success?]
    rescue StandardError => e
      [e.message, false]
    end

    # Chạy git trong luồng nền để SketchUp không bị treo khi mạng chậm
    def git_async(*args, &cb)
      job = { done: false }
      job[:thread] = Thread.new do
        out, ok = git_sync(*args)
        job.merge!(out: out, ok: ok, done: true)
      end
      @jobs << [job, cb]
      @timer ||= UI.start_timer(0.3, true) { pump }
    end

    def pump
      finished = @jobs.select { |j, _| j[:done] }
      finished.each do |job, cb|
        @jobs.delete([job, cb])
        cb.call(job[:out].to_s, job[:ok], job[:ok] ? nil : job[:out].to_s.strip)
      end
      return unless @jobs.empty?
      UI.stop_timer(@timer)
      @timer = nil
    end
  end
end

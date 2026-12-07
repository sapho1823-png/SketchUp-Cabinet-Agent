require 'json'

module CabinetAgent
  # Khung chat HtmlDialog trong SketchUp
  module UIPanel
    @dialog ||= nil
    @agent ||= nil
    @tokens ||= { 'in' => 0, 'out' => 0, 'cache' => 0 }

    module_function

    def agent
      @agent ||= Agent.new(self)
    end

    def show
      if @dialog&.visible?
        @dialog.bring_to_front
        return
      end
      @dialog = UI::HtmlDialog.new(
        dialog_title: 'Cabinet Agent', preferences_key: 'CabinetAgent.Chat',
        width: 420, height: 680, left: 80, top: 80, resizable: true,
        style: UI::HtmlDialog::STYLE_DIALOG
      )
      @dialog.set_file(File.join(PLUGIN_DIR, 'ui', 'chat.html'))
      register_callbacks
      @dialog.show
    end

    def register_callbacks
      d = @dialog
      d.add_action_callback('ready') { |_c| push_state }
      # payload: chuỗi thường (bản cũ) hoặc JSON {text, images:[{media_type, data}]} từ khung chat mới
      d.add_action_callback('ask') do |_c, payload|
        text, images = parse_ask(payload)
        reply_user(text) unless payload.to_s.start_with?('{') # khung chat mới tự hiện tin của anh kèm ảnh
        agent.ask(text, images)
      end
      d.add_action_callback('snapshot') { |_c| snapshot }
      d.add_action_callback('cancel') { |_c| ClaudeCodeBridge.cancel }
      d.add_action_callback('reset') { |_c| agent.reset; notify('Đã bắt đầu cuộc trò chuyện mới.') }
      d.add_action_callback('save_settings') do |_c, json|
        data = JSON.parse(json)
        data.delete('api_key') if data['api_key'].to_s.start_with?('••••') || data['api_key'].to_s.empty?
        Config.save(data)
        notify('Đã lưu cài đặt.')
        push_state
      end
      d.add_action_callback('save_profile') do |_c, json|
        StyleProfile.save(JSON.parse(json))
        notify('Đã lưu phong cách.')
        push_state
      rescue JSON::ParserError => e
        notify("JSON không hợp lệ: #{e.message}")
      end
      d.add_action_callback('scan_folder') do |_c|
        dir = UI.select_directory(title: 'Chọn thư mục chứa file .skp cũ')
        if dir
          status('Đang quét file mẫu...')
          r = Learner.scan_folder(dir)
          notify("Đã quét #{r[:files]} file, #{r[:groups]} group. Đang tổng hợp quy tắc...")
          status('Sẵn sàng')
        end
      end
      d.add_action_callback('set_mode') do |_c, mode|
        UIPanel.set_mode(mode)
      end
      d.add_action_callback('check_update') { |_c| Updater.check_and_prompt }
      d.add_action_callback('learn_now') { |_c| Learner.summarize; notify('Đang tổng hợp quy tắc từ nhật ký...') }
      d.add_action_callback('resolve_conflict') do |_c, idx, accept|
        Learner.resolve_conflict(idx, accept)
        push_state
      end
    end

    IMAGE_TYPES = %w[image/jpeg image/png image/gif image/webp].freeze
    MAX_IMAGES = 6

    def parse_ask(payload)
      s = payload.to_s
      return [s, []] unless s.start_with?('{')
      data = JSON.parse(s)
      images = Array(data['images']).select { |i| IMAGE_TYPES.include?(i['media_type']) && !i['data'].to_s.empty? }
      [data['text'].to_s, images.first(MAX_IMAGES)]
    rescue JSON::ParserError
      [s, []]
    end

    # Chụp khung nhìn SketchUp hiện tại, gửi về khung chat thành ảnh đính kèm
    def snapshot
      view = Sketchup.active_model.active_view
      return notify('Cửa sổ SketchUp đang thu nhỏ, mở ra rồi chụp lại.') if view.vpwidth < 50 || view.vpheight < 50
      w = [view.vpwidth, 1400].min
      h = (view.vpheight * w.to_f / view.vpwidth).round
      file = File.join(Config.data_dir, 'snapshot.jpg')
      ok = view.write_image(filename: file, width: w, height: h, antialias: true, compression: 0.85, transparent: false)
      return notify('Không chụp được màn hình SketchUp.') unless ok && File.exist?(file)
      data = [File.binread(file)].pack('m0')
      js('addAttachment', "data:image/jpeg;base64,#{data}", 'Màn hình SketchUp')
    rescue StandardError => e
      notify("Lỗi chụp màn hình: #{e.message}")
    end

    def set_mode(mode)
      Config.save('mode' => mode == 'train' ? 'train' : 'work')
      if Config.train?
        notify('Chế độ HỌC: agent ghi lại mọi thao tác, hỏi anh để rút quy tắc.')
      else
        notify('Chế độ LÀM VIỆC: vẽ nhanh theo profile, chỉ ghi lại khi anh sửa đồ agent vẽ.')
        Learner.summarize if Learner.pending? # học nốt phần còn lại trước khi chuyển
      end
      push_state
    end

    def js(fn, *args)
      return unless @dialog&.visible?
      @dialog.execute_script("#{fn}(#{args.map { |a| JSON.generate(a) }.join(',')})")
    end

    def push_state
      js('setState', { 'version' => Updater.current_version, 'git' => Updater.available?, 'config' => Config.public_view, 'profile' => StyleProfile.load, 'conflicts' => Learner.conflicts })
    end

    def reply_user(text)
      js('addMsg', 'user', text)
    end

    def reply(text)
      js('addMsg', 'agent', text)
    end

    def notify(text)
      js('addMsg', 'note', text)
    end

    def status(text)
      js('setStatus', text)
    end

    def usage(model, u)
      return unless u
      @tokens['in'] += u['input_tokens'].to_i
      @tokens['out'] += u['output_tokens'].to_i
      @tokens['cache'] += u['cache_read_input_tokens'].to_i
      js('setUsage', Router.name_of(model.to_s), @tokens)
    end

    def learned(count, conflicts)
      notify("Tự học: đã cập nhật #{count} quy tắc.") if count.to_i.positive?
      push_state
      js('showConflicts', conflicts) unless conflicts.empty?
    end
  end
end

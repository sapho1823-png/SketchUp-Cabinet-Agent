require 'json'

module CabinetAgent
  # Tự học: theo dõi khi anh Phong vẽ/đổi tên, quét file .skp cũ, rồi nhờ Haiku tổng hợp quy tắc.
  # Quan sát chạy nền, không gọi API. Chỉ khi đủ sự kiện mới gọi Haiku (rẻ) một lần.
  module Learner
    LOG = 'learning_log.jsonl'.freeze
    @names ||= {}       # persistent_id => tên đã biết
    @new_events ||= 0
    @conflicts ||= []

    class << self
      attr_reader :conflicts
    end

    module_function

    def log_path
      Config.path(LOG)
    end

    # Chế độ học: ghi mọi thao tác, tổng hợp sớm. Chế độ làm việc: chỉ ghi khi anh sửa đồ agent vẽ, để dành học sau.
    def record(event)
      return unless Config['learn_enabled']
      return unless Config.train? || event['type'] == 'correction'
      File.open(log_path, 'a:UTF-8') { |f| f.puts(event.merge('t' => Time.now.to_i, 'mode' => Config['mode']).to_json) }
      @new_events += 1
      batch = Config.train? ? [Config['learn_batch'].to_i / 4, 5].max : Float::INFINITY
      summarize if @new_events >= batch
    end

    # Đặc trưng của một group để học: tên, kích thước, tag, vật liệu, cha
    def features(g, parent = nil)
      {
        'name' => g.name,
        'dims' => Builder.dims_mm(g),
        'tag' => g.layer.name,
        'material' => g.material&.display_name,
        'parent' => parent&.name,
        'by_agent' => g.get_attribute(Builder::ATTR, 'by_agent') ? true : false,
        'part' => g.get_attribute(Builder::ATTR, 'part')
      }
    end

    # Ghi nhớ tên hiện tại của các group agent vừa tạo để phát hiện khi anh sửa
    def note_agent_entities
      Tools.walk(Sketchup.active_model.entities.to_a, []) { |g, _| @names[g.persistent_id] = g.name }
    end

    # Gọi từ observer khi một group bị sửa
    def on_group_changed(g, parent = nil)
      return unless g.valid? && g.is_a?(Sketchup::Group)
      old = @names[g.persistent_id]
      @names[g.persistent_id] = g.name
      return if old.nil? || old == g.name
      ev = features(g, parent).merge('type' => 'rename', 'old' => old)
      # Anh sửa tên do agent đặt = bài học quan trọng
      ev['type'] = 'correction' if ev['by_agent']
      record(ev)
    end

    def on_group_added(g, parent = nil)
      return unless g.valid? && g.is_a?(Sketchup::Group)
      @names[g.persistent_id] = g.name
      return if g.get_attribute(Builder::ATTR, 'by_agent')
      # Group anh tự vẽ: ghi lại khi đã có tên (thường đặt tên sau, observer rename sẽ bắt)
      record(features(g, parent).merge('type' => 'manual')) unless g.name.to_s.empty?
    end

    # Quét thư mục file .skp cũ mà không mở file: nạp như component rồi gỡ ra.
    def scan_folder(dir, limit: 50)
      files = Dir.glob(File.join(dir.tr('\\', '/'), '**', '*.skp')).first(limit)
      model = Sketchup.active_model
      samples = []
      model.start_operation('Agent: quét mẫu', true)
      files.each do |f|
        defn = model.definitions.load(f)
        walk_def(defn.entities, nil) { |g, p| samples << features(g, p).merge('file' => File.basename(f)) }
      rescue StandardError => e
        samples << { 'file' => File.basename(f), 'error' => e.message }
      end
      model.abort_operation # bỏ hết definitions vừa nạp
      File.open(log_path, 'a:UTF-8') { |io| samples.each { |s| io.puts(s.merge('type' => 'scan').to_json) } }
      @new_events += samples.size
      summarize
      { files: files.size, groups: samples.size }
    end

    def walk_def(ents, parent, &blk)
      ents.grep(Sketchup::Group).each do |g|
        blk.call(g, parent)
        walk_def(g.entities, g, &blk)
      end
      ents.grep(Sketchup::ComponentInstance).each { |ci| walk_def(ci.definition.entities, parent, &blk) }
    end

    # Haiku đọc nhật ký mới + profile, trả về thay đổi đề xuất và mâu thuẫn
    def summarize
      return unless File.exist?(log_path)
      return if Config['api_key'].to_s.empty? # chế độ Claude Code: Claude tự học theo CLAUDE.md
      @new_events = 0
      lines = File.readlines(log_path, encoding: 'UTF-8').last(400)
      prompt = <<~TXT
        Đây là style profile hiện tại (JSON) và nhật ký thao tác vẽ tủ của anh Phong trong SketchUp (JSONL).
        Sự kiện "correction" là khi anh sửa tên do agent đặt: ưu tiên cao nhất. "scan" là dữ liệu từ file cũ.
        Hãy rút ra quy tắc đặt tên, độ dày ván, tag, vật liệu. Chỉ đưa quy tắc xuất hiện lặp lại (>=3 lần) hoặc từ correction.
        Trả về đúng JSON: {"updates":[{"path":"naming.parts.left","value":"HT","evidence":"..."}],
        "rules":["câu quy tắc"],"conflicts":[{"path":"...","current":..., "proposed":..., "evidence":"..."}]}
        Giá trị nào khác với profile hiện tại thì đưa vào conflicts, không đưa vào updates.

        PROFILE:
        #{JSON.generate(StyleProfile.load)}

        LOG:
        #{lines.join}
      TXT
      body = {
        model: 'claude-haiku-5-5', max_tokens: 4000,
        output_config: { effort: 'low' },
        messages: [{ role: 'user', content: prompt }]
      }
      ClaudeClient.post(body) { |res, err| err ? UIPanel.notify("Tự học lỗi: #{err}") : apply(res) }
    end

    def apply(res)
      text = (res['content'] || []).select { |b| b['type'] == 'text' }.map { |b| b['text'] }.join
      json = JSON.parse(text[/\{.*\}/m] || '{}')
      (json['updates'] || []).each do |u|
        current = StyleProfile.get(u['path'])
        next unless current.nil? || current == u['value'] # khác profile thì phải hỏi anh (conflict)
        StyleProfile.set(u['path'], u['value'])
      end
      (json['rules'] || []).each { |r| StyleProfile.add_rule(r) }
      @conflicts = json['conflicts'] || []
      UIPanel.usage(res['model'], res['usage'])
      UIPanel.learned(json['updates']&.size.to_i + json['rules']&.size.to_i, @conflicts)
    rescue JSON::ParserError
      UIPanel.notify('Tự học: không đọc được kết quả tổng hợp.')
    end

    def resolve_conflict(index, accept)
      c = @conflicts[index.to_i]
      return unless c
      StyleProfile.set(c['path'], c['proposed']) if accept
      @conflicts.delete_at(index.to_i)
      UIPanel.learned(0, @conflicts)
    end

    # ---------- Observers ----------
    class EntsObserver < Sketchup::EntitiesObserver
      def onElementAdded(entities, entity)
        Learner.on_group_added(entity, entities.parent.is_a?(Sketchup::ComponentDefinition) ? entities.parent.instances.first : nil) if entity.is_a?(Sketchup::Group)
      end

      def onElementModified(entities, entity)
        Learner.on_group_changed(entity, entities.parent.is_a?(Sketchup::ComponentDefinition) ? entities.parent.instances.first : nil) if entity.is_a?(Sketchup::Group)
      end
    end

    class ModelObs < Sketchup::ModelObserver
      def onActivePathChanged(model)
        Learner.watch(model.active_entities)
      end

      def onPreSaveModel(_model)
        Learner.summarize if Learner.pending? && Config.train?
      end
    end

    class AppObs < Sketchup::AppObserver
      def onNewModel(model)
        Learner.attach(model)
      end

      def onOpenModel(model)
        Learner.attach(model)
      end
    end

    @watched ||= {}

    def pending?
      @new_events.positive?
    end

    def watch(ents)
      return if @watched[ents.object_id]
      ents.add_observer(EntsObserver.new)
      @watched[ents.object_id] = true
    end

    def attach(model)
      @watched = {}
      model.add_observer(ModelObs.new)
      watch(model.entities)
      note_agent_entities
    end

    def start
      Sketchup.add_observer(AppObs.new)
      attach(Sketchup.active_model)
    end
  end
end

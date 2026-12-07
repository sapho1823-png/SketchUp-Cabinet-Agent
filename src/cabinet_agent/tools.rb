require 'json'
require 'csv'

module CabinetAgent
  # Định nghĩa tool cho Claude và hàm thực thi trong SketchUp.
  module Tools
    def self.obj(props, required = [])
      { type: 'object', properties: props, required: required, additionalProperties: false }
    end

    NUM = { type: 'number' }.freeze
    STR = { type: 'string' }.freeze
    TARGET = { type: 'string', description: 'Tên group hoặc persistent_id. Bỏ trống = đang chọn (selection).' }.freeze

    DEFS = [
      { name: 'get_model_info',
        description: 'Tóm tắt model: đơn vị, số group cấp ngoài cùng và tên, selection hiện tại.',
        input_schema: obj({}) },
      { name: 'read_selection',
        description: 'Đọc chi tiết các group đang chọn: tên, kích thước mm, tag, vật liệu, ván con.',
        input_schema: obj({}) },
      { name: 'create_cabinet',
        description: 'Dựng tủ theo tham số (mm), kích thước phủ bì tính cả cánh; tự đặt tên/tag/vật liệu, khe cánh theo style profile. Gốc là góc trái-trước-dưới. Bỏ trống x để đặt sát tủ cuối cùng.',
        input_schema: obj({
          code: { type: 'string', description: 'Mã tủ, ví dụ TB1, TT2' },
          width: NUM, height: NUM, depth: NUM,
          x: NUM, y: NUM, z: NUM,
          shelves: { type: 'integer' }, doors: { type: 'integer' },
          thickness: NUM, back_thickness: NUM,
          top_joint: { type: 'string', enum: %w[inside overlay], description: 'inside: hông bao nắp (mặc định) | overlay: nắp phủ lên hông' },
          bottom_joint: { type: 'string', enum: %w[inside overlay], description: 'inside: hông bao đáy (mặc định) | overlay: đáy phủ lên hông' },
          plinth: { type: 'number', description: 'Chừa len chân (mm), 0 = không có. Mặc định theo profile' },
          plinth_recess: { type: 'number', description: 'Len chân trước lùi vào (mm), chỉ khi anh yêu cầu' },
          setback: { type: 'number', description: 'Nắp/đáy lùi so với mép trước (mm)' },
          dividers: { type: 'integer', description: 'Số vách đứng chia đều' },
          divider_gaps: { type: 'array', items: { type: 'number' }, description: 'Khoảng thông thủy từng khoang từ trái (mm); có thì số vách = số phần tử, cánh theo khoang' },
          divider_double: { description: 'true = mọi vách là vách kép (2 tấm ghép); hoặc mảng số thứ tự vách kép, vd [2]' },
          doors_per_bay: { type: 'array', items: { type: 'integer' }, description: 'Số cánh từng khoang khi vách không chia đều' },
          shelves_per_bay: { type: 'array', items: { type: 'integer' }, description: 'Số đợt từng khoang; trống = shelves cho mỗi khoang' },
          tiers: { type: 'integer', description: 'Số Tầng (vách ngang cố định) chia đều' },
          tier_gaps: { type: 'array', items: { type: 'number' }, description: 'Khoảng thông thủy từng tầng từ dưới lên (mm)' },
          tier_double: { description: 'true = mọi tầng là tầng kép (2 tấm ghép); hoặc mảng số thứ tự tầng kép' },
          tiers_per_bay: { type: 'array', items: { type: 'integer' }, description: 'Số tầng từng khoang (khoang ngăn bởi vách kép)' },
          tier_gaps_per_bay: { type: 'array', items: { type: 'array', items: { type: 'number' } }, description: 'Khoảng tầng từng khoang' },
          shelves_per_tier: { type: 'array', items: { type: 'integer' }, description: 'Số đợt từng tầng (từ dưới lên)' },
          shelf_through: { type: 'boolean', description: 'Đợt chạy xuyên vách (cả lòng tủ)' },
          shelf_setback: { type: 'number', description: 'Mép trước đợt lùi (mm), chỉ khi anh báo' },
          shelf_gaps: { type: 'array', items: { type: 'number' }, description: 'Khoảng hở (mm) từ mặt trên đáy/đợt dưới tới mặt dưới từng đợt; trống = chia đều' },
          top_rail: { type: 'number', description: 'Len nóc (mm): nắp hạ xuống, hông chạy suốt, hậu dừng ở nắp. Chỉ khi anh gọi; mặc định 50' },
          top_rail_parts: { type: 'array', items: { type: 'string', enum: %w[front back mid] }, description: 'Mặc định chỉ front' },
          top_rail_recess: { type: 'number', description: 'Len nóc trước lùi vào (mm), chỉ khi anh yêu cầu' },
          back_mount: { type: 'string', enum: %w[overlay inset groove], description: 'Kiểu lắp hậu: overlay áp sau phủ kín, inset lọt lòng, groove soi rãnh' },
          replace: { type: 'boolean', description: 'true = xóa tủ cùng mã rồi vẽ lại tại chỗ cũ' }
        }, %w[code width height depth]) },
      { name: 'add_outer_plinth',
        description: 'Thêm lớp Len chân ngoài chạy suốt dãy tủ sát nhau (mỗi tấm <= 2400, nối tại hông chung 2 tủ). Gọi sau khi vẽ xong dãy tủ có len chân.',
        input_schema: obj({ targets: { type: 'array', items: STR, description: 'Tên các tủ; bỏ trống = tất cả tủ có len chân trong model' } }) },
      { name: 'add_outer_top_rail',
        description: 'Thêm lớp Len nóc ngoài chạy suốt dãy tủ có len nóc (mỗi tấm <= 2400, nối tại hông chung 2 tủ).',
        input_schema: obj({ targets: { type: 'array', items: STR, description: 'Tên các tủ; bỏ trống = tất cả tủ có len nóc' } }) },
      { name: 'add_panel',
        description: 'Thêm một tấm ván hộp (mm) vào group cha (hoặc model). Dùng cho chi tiết lẻ: vách, chân, nẹp.',
        input_schema: obj({
          parent: TARGET, name: STR, part: { type: 'string', description: 'loại ván: left/right/top/bottom/back/shelf/door/divider/...' },
          x: NUM, y: NUM, z: NUM, dx: NUM, dy: NUM, dz: NUM, tag: STR, material: STR
        }, %w[name x y z dx dy dz]) },
      { name: 'rename_group',
        description: 'Đổi tên group.',
        input_schema: obj({ target: TARGET, new_name: STR }, %w[new_name]) },
      { name: 'set_tag',
        description: 'Gán tag (layer) cho group.',
        input_schema: obj({ target: TARGET, tag: STR }, %w[tag]) },
      { name: 'set_material',
        description: 'Gán vật liệu cho group.',
        input_schema: obj({ target: TARGET, material: STR }, %w[material]) },
      { name: 'update_style',
        description: 'Cập nhật style profile. path dạng "thickness" hoặc "naming.parts.left"; hoặc rule là một câu quy tắc mới. Chỉ dùng khi anh Phong xác nhận.',
        input_schema: obj({ path: STR, value_json: { type: 'string', description: 'Giá trị dạng JSON, ví dụ 18 hoặc "Hông trái"' }, rule: STR }) },
      { name: 'export_cutlist',
        description: 'Xuất bảng cắt ván (CSV) của các group đang chọn hoặc toàn model.',
        input_schema: obj({ scope: { type: 'string', enum: %w[selection model] } }) }
    ].freeze

    CODEX_DEF = { name: 'ask_codex',
                  description: 'Giao việc nặng cho Codex (viết script Ruby phức tạp, tổng hợp dữ liệu lớn, tính vật tư). Trả về tóm tắt. Chậm 10-60s, không dùng cho thao tác vẽ đơn giản.',
                  input_schema: obj({ task: { type: 'string', description: 'Mô tả việc rõ ràng, kèm dữ liệu cần thiết' } }, %w[task]) }.freeze

    RUBY_DEF = { name: 'run_ruby',
                 description: 'Chạy một đoạn Ruby SketchUp API (ví dụ script do Codex viết). Anh Phong sẽ được hỏi xác nhận. Gói trong 1 lệnh undo.',
                 input_schema: obj({ code: STR, summary: { type: 'string', description: 'Script làm gì, 1 câu' } }, %w[code summary]) }.freeze

    ASYNC = %w[ask_codex].freeze

    module_function

    def definitions
      list = DEFS + [RUBY_DEF]
      list += [CODEX_DEF] if Config['codex_enabled']
      list
    end

    def model
      Sketchup.active_model
    end

    # Chạy tool đồng bộ, trả về String (JSON) cho tool_result. Lỗi -> raise.
    def run(name, input)
      op = "Agent: #{name}"
      case name
      when 'get_model_info', 'read_selection', 'export_cutlist'
        send(name, input)
      when 'run_ruby'
        run_ruby(input)
      else
        model.start_operation(op, true)
        begin
          result = send(name, input)
          model.commit_operation
          result
        rescue StandardError
          model.abort_operation
          raise
        end
      end
    end

    # Chạy nhiều tool trong một lần (giảm số lượt gọi qua MCP). steps: [[tên, {tham số}], ...]
    def batch(steps)
      steps.map do |name, input|
        JSON.parse(run(name.to_s, (input || {}).transform_keys(&:to_s)))
      rescue StandardError => e
        { 'error' => "#{name}: #{e.message}" }
      end.to_json
    end

    # ---------- Đọc ----------
    def get_model_info(_input)
      top = model.entities.grep(Sketchup::Group).map(&:name)
      {
        units: 'mm',
        top_level_groups: top.first(60),
        top_level_count: top.size,
        selection: model.selection.map { |e| describe(e, depth: 0) }
      }.to_json
    end

    def read_selection(_input)
      sel = model.selection.to_a
      return { note: 'Không có gì đang chọn' }.to_json if sel.empty?
      sel.first(20).map { |e| describe(e, depth: 1) }.to_json
    end

    def describe(ent, depth: 0)
      h = { type: ent.typename, persistent_id: ent.persistent_id }
      if ent.respond_to?(:name)
        h[:name] = ent.name
        h[:dims_mm] = Builder.dims_mm(ent)
        h[:tag] = ent.layer.name
        h[:material] = ent.material&.display_name
      end
      if depth > 0 && ent.is_a?(Sketchup::Group)
        h[:children] = ent.entities.grep(Sketchup::Group).first(40).map { |c| describe(c, depth: depth - 1) }
      end
      h
    end

    # ---------- Ghi ----------
    def create_cabinet(input)
      name = StyleProfile.cabinet_name(input['code'])
      old = model.entities.grep(Sketchup::Group).select { |g| g.name == name }
      unless old.empty?
        raise "Mã tủ #{input['code']} đã có trong model. Hỏi anh: đổi mã khác, hay vẽ lại (truyền 'replace'=>true để xóa tủ cũ)." unless input['replace']
        input = input.merge('x' => old.first.bounds.min.x.to_mm) if input['x'].nil?
        model.entities.erase_entities(old)
      end
      res = Builder.cabinet(input)
      Learner.note_agent_entities
      res.to_json
    end

    def add_outer_plinth(input, kind: 'plinth')
      names = Array(input['targets']).map(&:to_s).reject(&:empty?)
      cabs = model.entities.grep(Sketchup::Group).select do |g|
        g.get_attribute(Builder::ATTR, 'part') == 'cabinet' && (names.empty? || names.include?(g.name)) &&
          g.get_attribute(Builder::ATTR, kind).to_f.positive?
      end
      raise(kind == 'plinth' ? 'Không có tủ nào có len chân' : 'Không có tủ nào có len nóc') if cabs.empty?
      Builder.outer_plinth(cabs, kind: kind).to_json
    end

    def add_outer_top_rail(input)
      add_outer_plinth(input, kind: 'top_rail')
    end

    def add_panel(input)
      parent = input['parent'].to_s.empty? ? nil : find(input['parent'])
      ents = parent ? parent.entities : model.active_entities
      if ents.grep(Sketchup::Group).any? { |g| g.name == input['name'] }
        raise "Đã có ván tên '#{input['name']}' ở đây. create_cabinet đã tạo đủ ván, không thêm lại."
      end
      g = Builder.panel(ents, input['name'], *%w[x y z dx dy dz].map { |k| input[k].to_f },
                        tag: input['tag'], material: input['material'], part: input['part'])
      Learner.note_agent_entities
      { name: g.name, persistent_id: g.persistent_id }.to_json
    end

    def rename_group(input)
      targets(input['target']).each { |e| e.name = input['new_name'] }
      { ok: true }.to_json
    end

    def set_tag(input)
      targets(input['target']).each { |e| Builder.apply_tag(e, input['tag']) }
      { ok: true }.to_json
    end

    def set_material(input)
      targets(input['target']).each { |e| Builder.apply_material(e, input['material']) }
      { ok: true }.to_json
    end

    def update_style(input)
      StyleProfile.add_rule(input['rule']) unless input['rule'].to_s.empty?
      if !input['path'].to_s.empty? && input.key?('value_json')
        StyleProfile.set(input['path'], JSON.parse("[#{input['value_json']}]").first)
      end
      { ok: true, version: StyleProfile.get('version') }.to_json
    end

    def export_cutlist(input)
      ents = input['scope'] == 'model' ? model.entities.to_a : model.selection.to_a
      rows = []
      walk(ents, []) do |g, path|
        next if g.entities.grep(Sketchup::Group).any? # chỉ lấy ván lá
        t, w, l = Builder.dims_mm(g)
        rows << [path.join('/'), g.name, l, w, t, g.material&.display_name.to_s, g.layer.name]
      end
      file = File.join(Config.data_dir, "cutlist_#{Time.now.strftime('%Y%m%d_%H%M%S')}.csv")
      File.write(file, "\uFEFF", encoding: 'UTF-8') # BOM để Excel đọc đúng tiếng Việt
      CSV.open(file, 'a:UTF-8') do |csv|
        csv << %w[Tu Ten Dai Rong Day VatLieu Tag]
        rows.each { |r| csv << r }
      end
      { file: file, panels: rows.size }.to_json
    end

    def run_ruby(input)
      ok = UI.messagebox("Agent muốn chạy script:\n#{input['summary']}\n\nCho phép?", MB_YESNO) == IDYES
      return { ok: false, note: 'Anh Phong từ chối chạy script' }.to_json unless ok
      model.start_operation('Agent: script', true)
      begin
        out = eval(input['code'], TOPLEVEL_BINDING) # rubocop:disable Security/Eval
        model.commit_operation
        { ok: true, result: out.inspect[0, 2000] }.to_json
      rescue Exception => e # rubocop:disable Lint/RescueException
        model.abort_operation
        raise "Script lỗi: #{e.class}: #{e.message}"
      end
    end

    # ---------- Tiện ích ----------
    def walk(ents, path, &blk)
      ents.grep(Sketchup::Group).each do |g|
        blk.call(g, path)
        walk(g.entities.to_a, path + [g.name], &blk)
      end
    end

    def targets(spec)
      return model.selection.grep(Sketchup::Group).to_a if spec.to_s.empty?
      [find(spec)]
    end

    def find(spec)
      if spec.to_s =~ /\A\d+\z/
        ent = model.find_entity_by_persistent_id(spec.to_i)
        return ent if ent
      end
      walk(model.entities.to_a, []) { |g, _| return g if g.name == spec }
      raise "Không tìm thấy group '#{spec}'"
    end
  end
end

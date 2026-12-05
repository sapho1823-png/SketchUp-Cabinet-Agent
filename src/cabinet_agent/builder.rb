module CabinetAgent
  # Dựng hình học bằng tham số (mm). Trục: X = rộng, Y = sâu (mặt trước y=0), Z = cao.
  module Builder
    ATTR = 'CabinetAgent'.freeze

    module_function

    def mm(v)
      v.to_f.mm
    end

    # Tạo một tấm ván dạng hộp, trả về group
    def panel(entities, name, x, y, z, dx, dy, dz, tag: nil, material: nil, part: nil)
      grp = entities.add_group
      pts = [[x, y, z], [x + dx, y, z], [x + dx, y + dy, z], [x, y + dy, z]].map { |p| Geom::Point3d.new(*p.map { |v| mm(v) }) }
      face = grp.entities.add_face(pts)
      face.reverse! if face.normal.z < 0
      face.pushpull(mm(dz))
      grp.name = name
      mark(grp, part: part)
      apply_tag(grp, tag)
      apply_material(grp, material)
      grp
    end

    def mark(grp, part: nil)
      grp.set_attribute(ATTR, 'by_agent', true)
      grp.set_attribute(ATTR, 'part', part.to_s) if part
    end

    def apply_tag(ent, tag_name)
      return if tag_name.to_s.empty?
      layers = Sketchup.active_model.layers
      ent.layer = layers[tag_name] || layers.add(tag_name)
    end

    # Màu mặc định theo tên vật liệu (vật liệu mới trong SketchUp có màu đen nếu không gán)
    COLOR_HINTS = [
      [/trang|white|tr[aắ]ng/i, [238, 236, 230]],
      [/hdf|hau|back/i, [196, 168, 128]],
      [/go|oak|soi|s[oồ]i|wood|walnut|[oó]c ch[oó]/i, [184, 142, 96]],
      [/xam|gray|grey|x[aá]m/i, [150, 150, 150]],
      [/den|black|đen/i, [45, 45, 45]],
      [/kem|cream/i, [240, 228, 200]]
    ].freeze

    def color_for(name)
      hit = COLOR_HINTS.find { |re, _| name.to_s =~ re }
      return Sketchup::Color.new(*hit[1]) if hit
      h = name.to_s.bytes.sum
      Sketchup::Color.new(150 + h % 90, 150 + (h * 7) % 90, 150 + (h * 13) % 90)
    end

    def apply_material(ent, mat_name)
      return if mat_name.to_s.empty?
      mats = Sketchup.active_model.materials
      mat = mats[mat_name] || mats.add(mat_name)
      # Sửa vật liệu đen do bản trước tạo ra (không có texture)
      mat.color = color_for(mat_name) if mat.texture.nil? && mat.color.to_a[0, 3] == [0, 0, 0]
      ent.material = mat
    end

    # Thùng tủ cơ bản: 2 hông, nóc, đáy, hậu, đợt, cánh
    # Bố trí cánh theo quy tắc: hở mép ngoài `edge`, hở giữa 2 cánh tổng `gap`.
    # Trả về [[x, z, rộng, cao], ...] (mm, so với mép trái-dưới của tủ)
    def door_layout(w, h, n, edge, gap)
      return [] if n <= 0
      dw = (w - 2 * edge - (n - 1) * gap) / n
      Array.new(n) { |i| [edge + i * (dw + gap), edge, dw, h - 2 * edge] }
    end

    # Kích thước thùng (mm) từ kích thước phủ bì. Kích thước tủ tính cả cánh nếu profile bật size_includes_door.
    # Trả về { depth_carcass:, door_y: } : thùng bắt đầu sau cánh + khe cánh-thùng.
    def carcass_depth(d, doors, door_t, offset, includes_door)
      return { carcass: d, front: 0.0 } unless includes_door && doors.positive?
      { carcass: d - door_t - offset, front: door_t + offset }
    end

    # Vị trí X để tủ mới đặt sát (hoặc cách cabinet_spacing) tủ do agent vẽ ở xa nhất bên phải
    def next_x(spacing)
      ends = Sketchup.active_model.entities.grep(Sketchup::Group).select do |g|
        g.get_attribute(ATTR, 'part') == 'cabinet'
      end.map { |g| g.bounds.max.x.to_mm }
      ends.empty? ? 0.0 : ends.max + spacing
    end

    # Thùng tủ cơ bản: 2 hông, nóc, đáy, hậu, đợt, cánh
    def cabinet(opts)
      p = StyleProfile
      code = opts['code'] || 'T1'
      w = opts['width'].to_f
      h = opts['height'].to_f
      d = opts['depth'].to_f
      t = (opts['thickness'] || p.get('thickness')).to_f
      bt = (opts['back_thickness'] || p.get('back_thickness')).to_f
      dt = (p.get('door_thickness') || t).to_f
      edge = (p.get('door_gap_edge') || 1.5).to_f
      gap = (p.get('door_gap_between') || 3).to_f
      offset = (p.get('door_offset') || 2).to_f
      shelves = opts['shelves'].to_i
      doors = opts['doors'].to_i
      raise ArgumentError, 'width/height/depth phải > 0' unless w > 0 && h > 0 && d > 0
      ox = opts['x'].nil? ? next_x((p.get('cabinet_spacing') || 0).to_f) : opts['x'].to_f
      oy, oz = (opts['y'] || 0).to_f, (opts['z'] || 0).to_f

      cd = carcass_depth(d, doors, dt, offset, p.get('size_includes_door') != false)
      y0 = cd[:front]          # mặt trước thùng
      body_d = cd[:carcass] - bt # chừa chỗ cho hậu
      raise ArgumentError, "Sâu #{d} quá nhỏ" unless body_d > 0

      tags = p.get('tags') || {}
      mats = p.get('materials') || {}
      model = Sketchup.active_model
      outer = model.active_entities.add_group
      outer.name = p.cabinet_name(code)
      mark(outer, part: 'cabinet')
      e = outer.entities
      ct, cm = tags['carcass'], mats['carcass']

      parts = []
      parts << panel(e, p.part_name(code, 'left'), 0, y0, 0, t, body_d, h, tag: ct, material: cm, part: 'left')
      parts << panel(e, p.part_name(code, 'right'), w - t, y0, 0, t, body_d, h, tag: ct, material: cm, part: 'right')
      parts << panel(e, p.part_name(code, 'bottom'), t, y0, 0, w - 2 * t, body_d, t, tag: ct, material: cm, part: 'bottom')
      parts << panel(e, p.part_name(code, 'top'), t, y0, h - t, w - 2 * t, body_d, t, tag: ct, material: cm, part: 'top')
      parts << panel(e, p.part_name(code, 'back'), 0, y0 + body_d, 0, w, bt, h, tag: tags['back'], material: mats['back'], part: 'back')

      if shelves > 0
        inner_h = h - 2 * t
        step = (inner_h - shelves * t) / (shelves + 1)
        shelves.times do |i|
          z = t + step * (i + 1) + t * i
          name = shelves > 1 ? "#{p.part_name(code, 'shelf')}#{i + 1}" : p.part_name(code, 'shelf')
          parts << panel(e, name, t, y0, z, w - 2 * t, body_d - 20, t, tag: ct, material: cm, part: 'shelf')
        end
      end

      door_layout(w, h, doors, edge, gap).each_with_index do |(x, z, dw, dh), i|
        name = doors > 1 ? "#{p.part_name(code, 'door')}#{i + 1}" : p.part_name(code, 'door')
        # Cánh nằm trước thùng, cách thùng `offset`
        parts << panel(e, name, x, y0 - offset - dt, z, dw, dt, dh, tag: tags['door'], material: mats['door'], part: 'door')
      end

      outer.transform!(Geom::Transformation.translation([mm(ox), mm(oy), mm(oz)]))
      # Trả luôn kích thước từng ván (mm, [dày, rộng, dài]) để khỏi phải đọc lại
      { 'group' => outer.name, 'persistent_id' => outer.persistent_id, 'x' => ox,
        'overall_mm' => [w, d, h], 'parts' => parts.map { |g| [g.name, dims_mm(g)] }.to_h }
    end

    # Kích thước bao (mm) đã sắp xếp: [dày, rộng, dài]. Dùng bounds trong hệ cha (đủ cho ván đặt thẳng trục).
    def dims_mm(ent)
      bb = ent.bounds
      [bb.width, bb.height, bb.depth].map { |v| v.to_mm.round(1) }.sort
    end
  end
end

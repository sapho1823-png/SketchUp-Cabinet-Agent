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

    def apply_material(ent, mat_name)
      return if mat_name.to_s.empty?
      mats = Sketchup.active_model.materials
      ent.material = mats[mat_name] || mats.add(mat_name)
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
      gap = (p.get('door_gap') || 2).to_f
      shelves = opts['shelves'].to_i
      doors = opts['doors'].to_i
      ox, oy, oz = (opts['x'] || 0).to_f, (opts['y'] || 0).to_f, (opts['z'] || 0).to_f
      raise ArgumentError, 'width/height/depth phải > 0' unless w > 0 && h > 0 && d > 0

      tags = p.get('tags') || {}
      mats = p.get('materials') || {}
      model = Sketchup.active_model
      outer = model.active_entities.add_group
      outer.name = p.cabinet_name(code)
      mark(outer, part: 'cabinet')
      e = outer.entities
      ct, cm = tags['carcass'], mats['carcass']
      body_d = d - bt # chừa chỗ cho hậu

      parts = []
      parts << panel(e, p.part_name(code, 'left'), 0, 0, 0, t, body_d, h, tag: ct, material: cm, part: 'left')
      parts << panel(e, p.part_name(code, 'right'), w - t, 0, 0, t, body_d, h, tag: ct, material: cm, part: 'right')
      parts << panel(e, p.part_name(code, 'bottom'), t, 0, 0, w - 2 * t, body_d, t, tag: ct, material: cm, part: 'bottom')
      parts << panel(e, p.part_name(code, 'top'), t, 0, h - t, w - 2 * t, body_d, t, tag: ct, material: cm, part: 'top')
      parts << panel(e, p.part_name(code, 'back'), 0, body_d, 0, w, bt, h, tag: tags['back'], material: mats['back'], part: 'back')

      if shelves > 0
        inner_h = h - 2 * t
        step = (inner_h - shelves * t) / (shelves + 1)
        shelves.times do |i|
          z = t + step * (i + 1) + t * i
          name = shelves > 1 ? "#{p.part_name(code, 'shelf')}#{i + 1}" : p.part_name(code, 'shelf')
          parts << panel(e, name, t, 0, z, w - 2 * t, body_d - 20, t, tag: ct, material: cm, part: 'shelf')
        end
      end

      if doors > 0
        dw = (w - gap * (doors + 1)) / doors
        doors.times do |i|
          x = gap + i * (dw + gap)
          name = doors > 1 ? "#{p.part_name(code, 'door')}#{i + 1}" : p.part_name(code, 'door')
          parts << panel(e, name, x, -t, gap, dw, t, h - 2 * gap, tag: tags['door'], material: mats['door'], part: 'door')
        end
      end

      outer.transform!(Geom::Transformation.translation([mm(ox), mm(oy), mm(oz)]))
      { 'group' => outer.name, 'persistent_id' => outer.persistent_id, 'parts' => parts.map(&:name) }
    end

    # Kích thước bao (mm) đã sắp xếp: [dày, rộng, dài]. Dùng bounds trong hệ cha (đủ cho ván đặt thẳng trục).
    def dims_mm(ent)
      bb = ent.bounds
      [bb.width, bb.height, bb.depth].map { |v| v.to_mm.round(1) }.sort
    end
  end
end

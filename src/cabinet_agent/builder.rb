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

    # Ván dựng từ biên dạng trong mặt YZ (mm), đùn theo X một đoạn dx. Dùng cho hông có khấu.
    def profile_panel(entities, name, x, pts_yz, dx, tag: nil, material: nil, part: nil)
      grp = entities.add_group
      pts = pts_yz.map { |y, z| Geom::Point3d.new(mm(x), mm(y), mm(z)) }
      face = grp.entities.add_face(pts)
      face.reverse! if face.normal.x < 0
      face.pushpull(mm(dx))
      grp.name = name
      mark(grp, part: part)
      apply_tag(grp, tag)
      apply_material(grp, material)
      grp
    end

    # Biên dạng hông (Y, Z) có khấu ở góc trước-dưới (rộng ny theo Y, cao nz theo Z)
    def notched_side_profile(y0, d, z0, z1, ny, nz)
      return [[y0, z0], [y0 + d, z0], [y0 + d, z1], [y0, z1]] unless ny.positive? && nz.positive?
      [[y0 + ny, z0], [y0 + d, z0], [y0 + d, z1], [y0, z1], [y0, z0 + nz], [y0 + ny, z0 + nz]]
    end

    # Biên dạng hông có khấu góc trước-dưới (bottom=[ny,nz]) và/hoặc trước-trên (top=[ny,nz])
    def side_profile(y0, d, z0, z1, bottom: [0, 0], top: [0, 0])
      bny, bnz = bottom
      tny, tnz = top
      pts = []
      if bny.positive? && bnz.positive?
        pts += [[y0 + bny, z0]]
      else
        pts << [y0, z0]
      end
      pts += [[y0 + d, z0], [y0 + d, z1]]
      if tny.positive? && tnz.positive?
        pts += [[y0 + tny, z1], [y0 + tny, z1 - tnz], [y0, z1 - tnz]]
      else
        pts << [y0, z1]
      end
      pts += [[y0, z0 + bnz], [y0 + bny, z0 + bnz]] if bny.positive? && bnz.positive?
      pts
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

    # Bố trí hậu. mount: overlay (áp sau phủ kín) | inset (lọt lòng) | groove (soi rãnh).
    # Tọa độ y tính từ mặt trước thùng; cd = sâu thùng (gồm hậu).
    # z0..h: chiều cao thùng (z0 = chiều cao len chân); lòng thùng theo Z là z0+t .. h-t.
    # Trả về { side_d: sâu hông/nắp/đáy, inner_d: khoảng trống trước hậu, back: [x, y, z, dx, dy, dz] }
    # cover_bottom: hậu trùm đáy (đáy dừng ở mặt trước hậu). to_floor: hậu kéo xuống tới sàn (che len chân),
    # không thì kéo xuống bằng mặt dưới đáy.
    # Trả thêm bottom_d: chiều sâu đáy.
    def back_layout(w, h, cd, t, bt, mount, offset, groove, z0 = 0, cover_bottom: false, to_floor: true)
      zi = z0 + t
      hi = h - t - zi
      case mount.to_s
      when 'inset', 'groove'
        y = cd - offset - bt
        g = mount.to_s == 'groove' ? groove : 0
        x, dx = t - g, w - 2 * t + 2 * g
        if cover_bottom
          zb = to_floor ? 0 : z0
          { side_d: cd, inner_d: y, bottom_d: y, back: [x, y, zb, dx, bt, h - t + g - zb] }
        else
          { side_d: cd, inner_d: y, bottom_d: cd, back: [x, y, zi - g, dx, bt, hi + 2 * g] }
        end
      else
        { side_d: cd - bt, inner_d: cd - bt, bottom_d: cd - bt, back: [0, cd - bt, z0, w, bt, h - z0] }
      end
    end

    # Len chân (chỉ kiểu hông bao đáy): trước lùi bằng mép đáy, sau sát hậu,
    # giữa vuông góc 2 len chân khi lòng >= 600: thêm 1 cái, mỗi 300 thêm 1, chia đều.
    # front_y: mép trước đáy; back_y: mặt trước hậu (y tính từ mặt trước thùng).
    # Trả về [[part, n, [x, y, z, dx, dy, dz]], ...]
    # basis: 'overall' (theo phủ bì, mặc định) | 'inner' (theo lòng giữa 2 hông) để đếm số len chân giữa
    def plinth_layout(w, t, plinth, front_y, back_y, start_w: 600, step_w: 300, basis: 'overall')
      return [] unless plinth.positive?
      inner = w - 2 * t
      list = [['plinth_front', nil, [t, front_y, 0, inner, t, plinth]],
              ['plinth_back', nil, [t, back_y - t, 0, inner, t, plinth]]]
      size = basis == 'inner' ? inner : w
      mids = size >= start_w ? 1 + ((size - start_w) / step_w).floor : 0
      span = back_y - t - (front_y + t)
      mids.times do |i|
        cx = t + inner * (i + 1) / (mids + 1)
        list << ['plinth_mid', mids > 1 ? i + 1 : nil, [cx - t / 2.0, front_y + t, 0, t, span, plinth]]
      end
      list
    end

    # Len nóc: như len chân nhưng ở trên nắp (nắp hạ xuống rail). parts: front/back/mid.
    # Trả về [[part, n, [x, y, z, dx, dy, dz]], ...]
    def top_rail_layout(w, h, t, rail, front_y, back_y, parts: ['front'], start_w: 600, step_w: 300, basis: 'overall')
      return [] unless rail.positive?
      keep = parts.map(&:to_s)
      plinth_layout(w, t, rail, front_y, back_y, start_w: start_w, step_w: step_w, basis: basis).filter_map do |part, n, (x, y, _z, dx, dy, dz)|
        kind = part.sub('plinth_', '')
        next unless keep.include?(kind)
        ["top_rail_#{kind}", n, [x, y, h - rail, dx, dy, dz]]
      end
    end

    # Đợt cố định: rộng lọt lòng 2 hông, mép trước bằng mặt thùng (lùi `setback` khi anh báo), sâu tới mặt trước hậu.
    # z_in..z_top: lòng tủ (mặt trên đáy .. mặt dưới nắp). gaps: khoảng hở (mm) từ mặt trên đáy / đợt dưới
    # tới mặt dưới đợt kế tiếp; trống thì chia đều. Đợt dài >= rail_min thì thêm nẹp đứng dưới mép trước, cao rail_h.
    # Trả về [[part, n, [x, y, z, dx, dy, dz]], ...]
    def shelf_layout(w, t, n, z_in, z_top, back_y, setback: 0, gaps: nil, rail_min: 600, rail_h: 50)
      return [] if n <= 0
      w, t, z_in, z_top = w.to_f, t.to_f, z_in.to_f, z_top.to_f
      len = w - 2 * t
      zs = if gaps && !gaps.empty?
             z = z_in
             Array.new(n) { |i| z += gaps[i] || gaps.last; zi = z; z += t; zi }
           else
             step = (z_top - z_in - n * t) / (n + 1)
             Array.new(n) { |i| z_in + step * (i + 1) + t * i }
           end
      list = []
      zs.each_with_index do |z, i|
        num = n > 1 ? i + 1 : nil
        list << ['shelf', num, [t, setback, z, len, back_y - setback, t]]
        list << ['shelf_rail', num, [t, setback, z - rail_h, len, t, rail_h]] if rail_min && len >= rail_min
      end
      list
    end

    # Vách đứng (lọt giữa nắp và đáy). w: phủ bì, t: dày ván.
    # count: số vách chia đều; gaps: khoảng thông thủy từng khoang từ trái (vách không chia đều);
    # double: true (mọi vách kép) | [số thứ tự vách kép, từ 1]; doors: tổng số cánh.
    # Quy tắc: cánh chia đều thì vách theo cánh (tâm vách tại khe 2 cánh khi số cánh chia hết số khoang);
    # vách không chia đều (gaps) thì cánh theo vách (mỗi khoang chia cánh riêng, mép tại tâm vách).
    # Trả về { dividers: [[x_trái, dày, kép?]], bays: [[x0, x1]] (lòng khoang), door_segments: [[x0, x1, số cánh]] }
    def divider_layout(w, t, count: 0, gaps: nil, double: false, doors: 0, doors_per_bay: nil, max_door_w: 600)
      w, t = w.to_f, t.to_f
      k = gaps && !gaps.empty? ? gaps.size : count.to_i
      return { dividers: [], bays: [[t, w - t]], door_segments: [[0.0, w, doors.to_i]] } if k <= 0
      dbl = ->(i) { double == true || double.to_s == 'true' || (double.is_a?(Array) && double.map(&:to_i).include?(i + 1)) }
      thick = Array.new(k) { |i| dbl.call(i) ? 2 * t : t }
      inner = w - 2 * t
      bays = k + 1
      centers =
        if gaps && !gaps.empty?
          x = t
          gaps.each_with_index.map { |g, i| x += g.to_f; c = x + thick[i] / 2; x += thick[i]; c }
        elsif doors.to_i.positive? && (doors.to_i % bays).zero?
          Array.new(k) { |i| w * (i + 1) / bays } # vách theo cánh
        else
          clear = (inner - thick.sum) / bays
          x = t
          Array.new(k) { |i| x += clear; c = x + thick[i] / 2; x += thick[i]; c }
        end
      divs = centers.each_with_index.map { |c, i| [c - thick[i] / 2, thick[i], dbl.call(i)] }
      edges = [t] + divs.flat_map { |x, d, _| [x, x + d] } + [w - t]
      bay_list = edges.each_slice(2).to_a
      segs =
        if gaps && !gaps.empty? && doors.to_i != 0
          bounds = [0.0] + centers + [w]
          bounds.each_cons(2).each_with_index.map do |(a, b), i|
            n = if doors_per_bay then Array(doors_per_bay)[i].to_i
                elsif (doors.to_i % bays).zero? then doors.to_i / bays
                else ((b - a) / max_door_w).ceil
                end
            [a, b, n]
          end
        else
          [[0.0, w, doors.to_i]]
        end
      { dividers: divs, bays: bay_list, door_segments: segs }
    end

    # Tầng (vách ngang cố định, lọt giữa nắp và đáy, không nẹp). z_in..z_top: lòng tủ.
    # count: số tầng chia đều; gaps: khoảng thông thủy từng ô từ dưới lên.
    # door_lo..door_hi: vùng cánh; khe cánh trên/dưới rơi đúng tâm tầng.
    # Trả về { tiers: [z đáy tấm], cells: [[z0, z1]], door_rows: [[a, b]] }
    # double: true (mọi tầng kép, 2 tấm ghép) | [số thứ tự tầng kép, từ 1]. kinds: [dày, kép?] từng tầng
    def tier_layout(z_in, z_top, t, count: 0, gaps: nil, door_lo: nil, door_hi: nil, double: false)
      z_in, z_top, t = z_in.to_f, z_top.to_f, t.to_f
      k = gaps && !gaps.empty? ? gaps.size : count.to_i
      dbl = ->(i) { double == true || double.to_s == 'true' || (double.is_a?(Array) && double.map(&:to_i).include?(i + 1)) }
      th = Array.new([k, 0].max) { |i| dbl.call(i) ? 2 * t : t }
      zs = if k <= 0 then []
           elsif gaps && !gaps.empty?
             z = z_in
             gaps.each_with_index.map { |g, i| z += g.to_f; zi = z; z += th[i]; zi }
           else
             clear = (z_top - z_in - th.sum) / (k + 1)
             z = z_in
             Array.new(k) { |i| z += clear; zi = z; z += th[i]; zi }
           end
      edges = [z_in] + zs.each_with_index.flat_map { |z, i| [z, z + th[i]] } + [z_top]
      lo, hi = (door_lo || z_in - t).to_f, (door_hi || z_top + t).to_f
      bounds = [lo] + zs.each_with_index.map { |z, i| z + th[i] / 2 } + [hi]
      { tiers: zs, kinds: th.each_with_index.map { |d, i| [d, dbl.call(i)] },
        cells: edges.each_slice(2).to_a, door_rows: bounds.each_cons(2).to_a }
    end

    # Len chân ngoài chạy suốt dãy tủ: gộp các tủ liền nhau (lệch <= tol) thành dãy.
    # Mỗi tấm <= max_len, mối nối ưu tiên đặt tại hông chung giữa 2 tủ; một tủ dài hơn max_len thì chia đều tủ đó.
    # items: [[x0, x1, tên], ...] -> [[x, dài, [tên tủ]], ...]
    def outer_plinth_pieces(items, max_len, tol: 1.0)
      runs = []
      items.sort_by(&:first).each do |a, b, n|
        if runs.any? && a - runs.last.last[1] <= tol
          runs.last << [a, b, n]
        else
          runs << [[a, b, n]]
        end
      end
      pieces = []
      runs.each do |cabs|
        cur = nil
        cabs.each do |a, b, n|
          if cur && b - cur[0] <= max_len + 1e-6
            cur[1] = b
            cur[2] << n
            next
          end
          pieces << [cur[0], cur[1] - cur[0], cur[2]] if cur
          len = (b - a).to_f
          if len > max_len
            k = (len / max_len).ceil
            k.times { |i| pieces << [a + i * len / k, len / k, [n]] }
            cur = nil
          else
            cur = [a, b, [n]]
          end
        end
        pieces << [cur[0], cur[1] - cur[0], cur[2]] if cur
      end
      pieces
    end

    # Dựng len chân ngoài cho các tủ (group). Đặt ở mặt trước tủ (lùi plinth_recess), cao = len chân tủ.
    # kind: 'plinth' (len chân ngoài) | 'top_rail' (len nóc ngoài, đặt trên đỉnh tủ)
    def outer_plinth(cabinets, kind: 'plinth')
      top = kind == 'top_rail'
      hkey, fkey = top ? %w[top_rail top_rail_front_y] : %w[plinth plinth_front_y]
      opart = top ? 'top_rail_outer' : 'plinth_outer'
      p = StyleProfile
      raise ArgumentError, 'Cần ít nhất 1 tủ' if cabinets.empty?
      heights = cabinets.map { |g| g.get_attribute(ATTR, hkey).to_f }
      plinth = heights.max
      raise ArgumentError, (top ? 'Các tủ không có len nóc' : 'Các tủ không có len chân') unless plinth.positive?
      t = (p.get('thickness') || 17).to_f
      max_len = (p.get('outer_plinth_max') || 2400).to_f
      # Nằm ngay trước len chân từng tủ (len tủ lùi thì len ngoài lùi theo)
      y = cabinets.map { |g| g.transformation.origin.y.to_mm + g.get_attribute(ATTR, fkey).to_f }.min - t
      pieces = outer_plinth_pieces(cabinets.map { |g| [g.bounds.min.x.to_mm, g.bounds.max.x.to_mm, g.name] }, max_len)
      # Len nóc ngoài: mặt trên bằng đỉnh tủ cao nhất
      z0 = top ? cabinets.map { |g| g.bounds.max.z.to_mm }.max - plinth : 0
      model = Sketchup.active_model
      grp = model.active_entities.add_group
      ordered = cabinets.sort_by { |g| g.bounds.min.x }
      grp.name = p.part_name(ordered.map(&:name).join('+'), opart)
      # Vẽ lại thì thay lớp len ngoài cũ cùng tên hoặc của cùng các tủ
      names = ordered.map(&:name)
      old = model.active_entities.grep(Sketchup::Group).select do |g|
        next false if g == grp || g.get_attribute(ATTR, 'part') != "#{opart}_group"
        cabs = g.get_attribute(ATTR, 'cabinets').to_s
        next true if g.name == grp.name || (cabs.split('|') & names).any?
        # Lớp len ngoài vẽ từ bản cũ (chưa có 'cabinets'): xoá nếu nằm chồng dãy tủ
        cabs.empty? && ordered.any? do |c|
          g.bounds.min.x < c.bounds.max.x && g.bounds.max.x > c.bounds.min.x
        end
      end
      model.active_entities.erase_entities(old) unless old.empty?
      mark(grp, part: "#{opart}_group")
      grp.set_attribute(ATTR, 'cabinets', names.join('|'))
      tags = p.get('tags') || {}
      mats = p.get('materials') || {}
      # Tên: "Tủ 1+Tủ 2-Len chân ngoài"; tủ quá dài bị chia thì đánh số
      counts = Hash.new(0)
      pieces.each { |_, _, ns| counts[ns.join('+')] += 1 }
      seen = Hash.new(0)
      parts = pieces.map do |x, len, ns|
        code = ns.join('+')
        n = counts[code] > 1 ? (seen[code] += 1) : nil
        panel(grp.entities, p.part_name(code, opart, n), x, y, z0, len, t, plinth,
              tag: tags['carcass'], material: mats['carcass'], part: opart)
      end
      { 'group' => grp.name, 'pieces' => parts.map { |g| [g.name, dims_mm(g)] }.to_h }
    end

    # Bố trí thùng (thuần toán, mm, so với góc trái-trước-dưới của tủ; y tính từ mặt trước thùng).
    # top_joint / bottom_joint: inside (hông bao nắp/đáy) | overlay (nắp/đáy phủ lên hông).
    # plinth: chừa len chân (đáy nâng lên); setback: nắp/đáy lùi so với mép trước.
    # Trả về [[part, [x, y, z, dx, dy, dz]], ...] cho hông, nắp, đáy
    def carcass_layout(w, h, side_d, t, top_joint, bottom_joint, plinth, setback, bottom_d: side_d, top_rail: 0)
      side_z0 = bottom_joint == 'overlay' ? plinth + t : 0
      side_z1 = top_joint == 'overlay' ? h - t : h
      tw = top_joint == 'overlay' ? [0, w] : [t, w - 2 * t]
      bw = bottom_joint == 'overlay' ? [0, w] : [t, w - 2 * t]
      [
        ['left',   [0, 0, side_z0, t, side_d, side_z1 - side_z0]],
        ['right',  [w - t, 0, side_z0, t, side_d, side_z1 - side_z0]],
        ['bottom', [bw[0], setback, plinth, bw[1], bottom_d - setback, t]],
        ['top',    [tw[0], setback, h - top_rail - t, tw[1], side_d - setback, t]]
      ]
    end

    # Độ dày hậu mặc định: theo luật khớp tên tủ (vd "Bếp" -> 3), không thì back_thickness
    def default_back_thickness(code)
      rule = (StyleProfile.get('back_rules') || []).find { |r| code.to_s.downcase.include?(r['match'].to_s.downcase) }
      (rule && rule['thickness']) || StyleProfile.get('back_thickness')
    end

    # Vị trí X để tủ mới đặt sát (hoặc cách cabinet_spacing) vật thể xa nhất bên phải
    def next_x(spacing)
      # Tính mọi group/component cấp ngoài đang hiện (cả đồ anh tự vẽ) để không đè lên
      ends = Sketchup.active_model.entities.select do |g|
        (g.is_a?(Sketchup::Group) || g.is_a?(Sketchup::ComponentInstance)) && g.visible? && g.bounds.valid?
      end.map { |g| g.bounds.max.x.to_mm }
      ends.empty? ? 0.0 : ends.max + spacing
    end

    # Thùng tủ cơ bản: 2 hông, nắp, đáy, hậu, đợt, cánh
    def cabinet(opts)
      p = StyleProfile
      code = opts['code'] || 'T1'
      w = opts['width'].to_f
      h = opts['height'].to_f
      d = opts['depth'].to_f
      t = (opts['thickness'] || p.get('thickness')).to_f
      bt = (opts['back_thickness'] || default_back_thickness(code)).to_f
      mount = (opts['back_mount'] || p.get('back_mount') || 'groove').to_s
      top_joint = (opts['top_joint'] || p.get('top_joint') || 'inside').to_s
      bottom_joint = (opts['bottom_joint'] || p.get('bottom_joint') || 'inside').to_s
      plinth = (opts['plinth'] || p.get('plinth_height') || 0).to_f
      plinth = 0.0 if bottom_joint == 'overlay' # đáy phủ hông thì hạ sát sàn
      # Len nóc: chỉ khi anh gọi (top_rail => true hoặc số mm); nắp phủ hông thì không có
      tr = opts.key?('top_rail') ? opts['top_rail'] : p.get('top_rail')
      rail = case tr
             when true, 'true' then (p.get('top_rail_height') || 50).to_f
             when nil, false, 'false' then 0.0
             else tr.to_f
             end
      rail = 0.0 if top_joint == 'overlay'
      rail_parts = Array(opts['top_rail_parts'] || p.get('top_rail_parts') || ['front'])
      rail_recess = (opts['top_rail_recess'] || p.get('top_rail_recess') || 0).to_f
      setback = (opts['setback'] || p.get('top_bottom_setback') || 0).to_f
      dt = (p.get('door_thickness') || t).to_f
      edge = (p.get('door_gap_edge') || 1.5).to_f
      gap = (p.get('door_gap_between') || 3).to_f
      offset = (p.get('door_offset') || 2).to_f
      shelves = opts['shelves'].to_i
      doors = opts['doors'].to_i
      raise ArgumentError, 'width/height/depth phải > 0' unless w > 0 && h > 0 && d > 0
      raise ArgumentError, "Len chân #{plinth} / len nóc #{rail} quá cao" unless h - plinth - rail > 2 * t + 50
      ox = opts['x'].nil? ? next_x((p.get('cabinet_spacing') || 0).to_f) : opts['x'].to_f
      oy, oz = (opts['y'] || 0).to_f, (opts['z'] || 0).to_f

      cd = carcass_depth(d, doors, dt, offset, p.get('size_includes_door') != false)
      y0 = cd[:front] # mặt trước thùng
      # Hậu dừng ở nắp (không lên len nóc)
      bl = back_layout(w, h - rail, cd[:carcass], t, bt, mount,
                       (p.get('back_offset') || 10).to_f, (p.get('back_groove_depth') || 7).to_f, plinth,
                       cover_bottom: plinth.positive? && p.get('back_covers_bottom_with_plinth') != false,
                       to_floor: p.get('back_to_floor') != false)
      raise ArgumentError, "Sâu #{d} quá nhỏ" unless bl[:inner_d] > 20

      tags = p.get('tags') || {}
      mats = p.get('materials') || {}
      model = Sketchup.active_model
      outer = model.active_entities.add_group
      outer.name = p.cabinet_name(code)
      mark(outer, part: 'cabinet')
      e = outer.entities
      ct, cm = tags['carcass'], mats['carcass']

      parts = []
      recess = (opts['plinth_recess'] || p.get('plinth_recess') || 0).to_f
      carcass_layout(w, h, bl[:side_d], t, top_joint, bottom_joint, plinth, setback,
                     bottom_d: bl[:bottom_d], top_rail: rail).each do |part, (x, y, z, dx, dy, dz)|
        notch_b = recess.positive? && plinth.positive? && z.zero? ? [setback + recess, plinth] : [0, 0]
        notch_t = rail_recess.positive? && rail.positive? && (z + dz - h).abs < 0.01 ? [setback + rail_recess, rail] : [0, 0]
        if %w[left right].include?(part) && (notch_b[0].positive? || notch_t[0].positive?)
          # Len chân / len nóc lùi vào thì khấu góc trước-dưới / trước-trên của 2 hông
          prof = side_profile(y0 + y, dy, z, z + dz, bottom: notch_b, top: notch_t)
          parts << profile_panel(e, p.part_name(code, part), x, prof, dx, tag: ct, material: cm, part: part)
        else
          parts << panel(e, p.part_name(code, part), x, y0 + y, z, dx, dy, dz, tag: ct, material: cm, part: part)
        end
      end
      # Len chân: mặt trước hậu (hoặc mép sau hông nếu hậu áp sau). Lùi chỉ khi anh yêu cầu.
      outer.set_attribute(ATTR, 'plinth', plinth)
      outer.set_attribute(ATTR, 'plinth_front_y', y0 + setback + recess) # mặt trước len chân (mm, trong tủ)
      back_face = mount == 'overlay' ? bl[:side_d] : bl[:back][1]
      plinth_layout(w, t, plinth, setback + recess, back_face,
                    start_w: (p.get('plinth_mid_from') || 600).to_f,
                    step_w: (p.get('plinth_mid_step') || 300).to_f,
                    basis: (p.get('plinth_mid_basis') || 'overall').to_s).each do |part, n, (x, y, z, dx, dy, dz)|
        parts << panel(e, p.part_name(code, part, n), x, y0 + y, z, dx, dy, dz, tag: ct, material: cm, part: part)
      end
      outer.set_attribute(ATTR, 'top_rail', rail)
      outer.set_attribute(ATTR, 'top_rail_front_y', y0 + setback + rail_recess)
      top_rail_layout(w, h, t, rail, setback + rail_recess, back_face, parts: rail_parts,
                      start_w: (p.get('plinth_mid_from') || 600).to_f,
                      step_w: (p.get('plinth_mid_step') || 300).to_f,
                      basis: (p.get('plinth_mid_basis') || 'overall').to_s).each do |part, n, (x, y, z, dx, dy, dz)|
        parts << panel(e, p.part_name(code, part, n), x, y0 + y, z, dx, dy, dz, tag: ct, material: cm, part: part)
      end
      bx, by, bz, bdx, bdy, bdz = bl[:back]
      back = panel(e, p.part_name(code, 'back'), bx, y0 + by, bz, bdx, bdy, bdz, tag: tags['back'], material: mats['back'], part: 'back')
      back.set_attribute(ATTR, 'back_mount', mount)
      parts << back

      # Vách đứng
      dl = divider_layout(w, t, count: opts['dividers'].to_i, gaps: opts['divider_gaps'] && Array(opts['divider_gaps']).map(&:to_f),
                          double: opts['divider_double'] || false, doors: doors, doors_per_bay: opts['doors_per_bay'])
      z_in, z_top = plinth + t, h - rail - t
      singles = dl[:dividers].count { |_, _, d| !d }
      doubles = dl[:dividers].count { |_, _, d| d }
      si = di = 0
      dl[:dividers].each do |x, dd, dbl|
        if dbl
          di += 1
          tag_n = doubles > 1 ? di.to_s : ''
          %w[A B].each_with_index do |ab, j|
            nm = "#{p.part_name(code, 'divider_double')} #{tag_n}#{ab}"
            parts << panel(e, nm, x + j * t, y0, z_in, t, bl[:inner_d], z_top - z_in, tag: ct, material: cm, part: 'divider')
          end
        else
          si += 1
          parts << panel(e, p.part_name(code, 'divider', singles > 1 ? si : nil), x, y0, z_in, dd, bl[:inner_d], z_top - z_in, tag: ct, material: cm, part: 'divider')
        end
      end

      # Tầng: vách chạy suốt, tầng cắt theo khoang. Mặc định mọi khoang cùng cao độ;
      # tiers_per_bay / tier_gaps_per_bay cho từng khoang riêng (khoang ngăn bởi vách kép).
      tier_for = lambda do |bi|
        cnt = opts['tiers_per_bay'] ? Array(opts['tiers_per_bay'])[bi].to_i : opts['tiers'].to_i
        gp = opts['tier_gaps_per_bay'] ? Array(Array(opts['tier_gaps_per_bay'])[bi]).map(&:to_f) : (opts['tier_gaps'] && Array(opts['tier_gaps']).map(&:to_f))
        tier_layout(z_in, z_top, t, count: cnt, gaps: gp, door_lo: plinth, door_hi: h - rail, double: opts['tier_double'] || false)
      end
      tl_bays = dl[:bays].each_index.map { |bi| tier_for.call(bi) }
      # Tên: số theo mức tầng từ dưới lên trong khoang; bị vách cắt thì thêm trái/phải (>= 3 khoang: K1, K2...)
      bays_with = dl[:bays].each_index.select { |bi| tl_bays[bi][:tiers].any? }
      split = dl[:bays].size > 1 && bays_with.any?
      side = ->(bi) { dl[:bays].size == 2 ? (bi.zero? ? ' trái' : ' phải') : " K#{bi + 1}" }
      dl[:bays].each_with_index do |(xa, xb), bi|
        kinds = tl_bays[bi][:kinds]
        n_single = kinds.count { |_, d| !d }
        n_double = kinds.count { |_, d| d }
        si_ = di_ = 0
        sfx = split ? side.call(bi) : ''
        tl_bays[bi][:tiers].each_with_index do |z, i|
          if kinds[i][1]
            di_ += 1
            num = split || n_double > 1 ? di_.to_s : ''
            %w[A B].each_with_index do |ab, j|
              nm = "#{p.part_name(code, 'tier_double')} #{num}#{ab}#{sfx}"
              parts << panel(e, nm, xa, y0, z + j * t, xb - xa, bl[:inner_d], t, tag: ct, material: cm, part: 'tier')
            end
          else
            si_ += 1
            nm = p.part_name(code, 'tier', split || n_single > 1 ? si_ : nil) + sfx
            parts << panel(e, nm, xa, y0, z, xb - xa, bl[:inner_d], t, tag: ct, material: cm, part: 'tier')
          end
        end
      end

      # Đợt: theo từng ô (tầng x khoang); shelf_through => chạy xuyên vách (khấu âm dương làm sau)
      sh_opts = { setback: (opts['shelf_setback'] || p.get('shelf_setback') || 0).to_f,
                  gaps: opts['shelf_gaps'] && Array(opts['shelf_gaps']).map(&:to_f),
                  rail_min: (p.get('shelf_rail_min') || 600).to_f,
                  rail_h: (p.get('shelf_rail_height') || 50).to_f }
      through = opts['shelf_through']
      bays = through ? [[t, w - t]] : dl[:bays]
      per_bay = opts['shelves_per_bay'] ? Array(opts['shelves_per_bay']).map(&:to_i) : Array.new(bays.size, shelves)
      per_tier = opts['shelves_per_tier'] && Array(opts['shelves_per_tier']).map(&:to_i)
      shelf_list = []
      bays.each_with_index do |(xa, xb), bi|
        cells = (through ? tl_bays[0] : tl_bays[bi])[:cells]
        cells.each_with_index do |(c0, c1), ci|
          n = per_tier ? per_tier[ci].to_i : per_bay[bi].to_i
          shelf_layout(xb - xa + 2 * t, t, n, c0, c1, bl[:inner_d], **sh_opts).each do |part, _n, (x, y, z, dx, dy, dz)|
            shelf_list << [part, [x + xa - t, y, z, dx, dy, dz]]
          end
        end
      end
      n_sh = shelf_list.count { |pt, _| pt == 'shelf' }
      k = 0
      shelf_list.each do |part, (x, y, z, dx, dy, dz)|
        k += 1 if part == 'shelf'
        parts << panel(e, p.part_name(code, part, n_sh > 1 ? k : nil), x, y0 + y, z, dx, dy, dz, tag: ct, material: cm, part: part)
      end

      # Cánh phủ từ đáy (trên len chân) tới nắp (dưới len nóc); có vách không chia đều thì cánh theo khoang;
      # có tầng thì mỗi tầng cánh riêng, khe trên/dưới tại tâm tầng.
      segs = dl[:door_segments]
      # Các khoang có tầng riêng khác nhau thì cánh theo khoang (mép cánh tại tâm vách)
      if dl[:bays].size > 1 && tl_bays.map { |tl| tl[:door_rows] }.uniq.size > 1 && segs.size == 1
        nb = dl[:bays].size
        bounds = [0.0] + dl[:dividers].map { |x, d, _| x + d / 2 } + [w]
        segs = bounds.each_cons(2).each_with_index.map do |(a, b), i|
          n = if opts['doors_per_bay'] then Array(opts['doors_per_bay'])[i].to_i
              elsif (doors % nb).zero? then doors / nb
              else ((b - a) / 600.0).ceil
              end
          [a, b, n]
        end
      end
      door_rects = segs.flat_map do |a, b, n|
        mid = (a + b) / 2
        bi = dl[:bays].index { |xa, xb| mid >= xa - t && mid <= xb + t } || 0
        tl_bays[bi][:door_rows].flat_map do |ra, rb|
          door_layout(b - a, rb - ra, n, edge, gap).map { |x, z, dw, dh| [a + x, ra + z, dw, dh] }
        end
      end
      door_rects.each_with_index do |(x, z, dw, dh), i|
        name = p.part_name(code, 'door', door_rects.size > 1 ? i + 1 : nil)
        # Cánh nằm trước thùng, cách thùng `offset`
        parts << panel(e, name, x, y0 - offset - dt, z, dw, dt, dh, tag: tags['door'], material: mats['door'], part: 'door')
      end

      outer.transform!(Geom::Transformation.translation([mm(ox), mm(oy), mm(oz)]))
      # Trả luôn kích thước từng ván (mm, [dày, rộng, dài]) để khỏi phải đọc lại
      { 'group' => outer.name, 'persistent_id' => outer.persistent_id, 'x' => ox,
        'overall_mm' => [w, d, h], 'back' => { 'thickness' => bt, 'mount' => mount },
        'joints' => { 'top' => top_joint, 'bottom' => bottom_joint, 'plinth' => plinth, 'top_rail' => rail, 'setback' => setback },
        'parts' => parts.map { |g| [g.name, dims_mm(g)] }.to_h }
    end

    # Kích thước bao (mm) đã sắp xếp: [dày, rộng, dài]. Dùng bounds trong hệ cha (đủ cho ván đặt thẳng trục).
    def dims_mm(ent)
      bb = ent.bounds
      [bb.width, bb.height, bb.depth].map { |v| v.to_mm.round(1) }.sort
    end
  end
end

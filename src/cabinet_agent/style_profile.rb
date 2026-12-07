require 'json'

module CabinetAgent
  # Hồ sơ phong cách vẽ của anh Phong. Agent tự cập nhật từ quan sát, anh sửa được trong tab "Phong cách".
  module StyleProfile
    DEFAULT = {
      'units' => 'mm',
      'thickness' => 17,
      'back_thickness' => 10,        # hậu mặc định khi không nói độ dày
      'back_rules' => [{ 'match' => 'Bếp', 'thickness' => 3 }], # tủ bếp dùng hậu 3mm
      'back_mount' => 'groove',      # mặc định soi rãnh. overlay (áp sau phủ kín) | inset (lọt lòng) | groove (soi rãnh)
      'back_offset' => 10,           # lọt lòng / soi rãnh: hậu cách mép sau thùng (mm)
      'back_groove_depth' => 7,      # soi rãnh sâu 7mm
      'back_common' => [10, 17, 3],
      'top_joint' => 'inside',       # inside: hông bao nắp | overlay: nắp phủ lên hông
      'bottom_joint' => 'inside',    # inside: hông bao đáy | overlay: đáy phủ lên hông
      'plinth_height' => 100,        # chừa len chân 10cm (đáy nâng lên)
      'top_bottom_setback' => 0,     # nắp/đáy lùi so với mép trước
      'plinth_mid_from' => 600,      # lòng tủ >= 600 thì thêm len chân giữa
      'plinth_mid_step' => 300,      # mỗi 300 thêm 1 len chân giữa
      'plinth_mid_basis' => 'overall', # đếm theo kích thước phủ bì
      'back_covers_bottom_with_plinth' => true, # có len chân thì hậu trùm đáy
      'back_to_floor' => true,       # hậu phủ hết xuống tới sàn, che len chân
      'plinth_recess' => 0,          # len chân trước chỉ lùi khi anh yêu cầu
      'outer_plinth_max' => 2400,    # len chân ngoài: mỗi tấm <= 2400, nối tại hông chung 2 tủ; tên 'Tủ 1+Tủ 2-Len chân ngoài'
      'top_rail' => false,           # len nóc: chỉ có khi anh gọi
      'top_rail_height' => 50,       # nắp hạ xuống 50, hông chạy suốt lên đỉnh, hậu dừng ở nắp
      'top_rail_parts' => ['front'], # mặc định chỉ len nóc trước (thêm 'back', 'mid' khi anh yêu cầu)
      'top_rail_recess' => 0,        # lùi khi anh yêu cầu, lùi thì khấu góc trước-trên 2 hông
      'shelf_type' => 'fixed',       # đợt cố định: rộng lọt lòng 2 hông
      'shelf_setback' => 0,          # mép trước đợt bằng mặt thùng, lùi khi anh báo
      'shelf_rail_min' => 600,       # đợt dài > 599 thì thêm nẹp đợt
      'shelf_rail_height' => 50,     # nẹp đợt rộng 50, đứng dưới mép trước đợt
      'divider_setback' => 0,        # vách đứng lọt giữa nắp/đáy, mép trước bằng mặt thùng, đụng hậu
      'side_plinth' => false,        # không len chân hông cho tủ đầu dãy
      'size_includes_door' => true,  # kích thước tủ là phủ bì, tính cả cánh
      'door_offset' => 2,            # cánh cách thùng tủ (mm)
      'door_gap_between' => 3,       # khe giữa 2 cánh (tổng, mm)
      'door_gap_edge' => 1.5,        # khe cánh với mép ngoài (mm)
      'cabinet_spacing' => 0,        # tủ cạnh nhau đặt sát
      'naming' => {
        'cabinet' => '{code}',
        'part' => '{code}-{part}',
        'number' => '{part} {n}',     # ván cùng loại: "Đợt 1", "Cánh 2"
        'parts' => {
          'left' => 'Hông trái', 'right' => 'Hông phải', 'top' => 'Nắp', 'bottom' => 'Đáy',
          'back' => 'Hậu', 'shelf' => 'Đợt', 'door' => 'Cánh', 'divider' => 'Vách',
          'plinth' => 'Len chân', 'plinth_front' => 'Len chân trước', 'plinth_back' => 'Len chân sau',
          'plinth_mid' => 'Len chân giữa', 'plinth_outer' => 'Len chân ngoài',
          'top_rail_front' => 'Len nóc trước', 'top_rail_back' => 'Len nóc sau', 'top_rail_mid' => 'Len nóc giữa',
          'top_rail_outer' => 'Len nóc ngoài', 'shelf_rail' => 'Nẹp đợt', 'divider_double' => 'Vách kép', 'tier' => 'Tầng', 'tier_double' => 'Tầng kép', 'rail' => 'Đố', 'drawer_front' => 'Mặt hộc',
          'drawer_side' => 'Hông hộc', 'drawer_bottom' => 'Đáy hộc', 'drawer_back' => 'Hậu hộc',
          'cover' => 'Tấm ốp'
        }
      },
      'tags' => { 'carcass' => 'THUNG', 'door' => 'CANH', 'back' => 'HAU' },
      'materials' => { 'carcass' => 'MDF_Trang', 'door' => 'MDF_Trang', 'back' => 'HDF' },
      'rules' => [
        'Kích thước tủ là kích thước phủ toàn bộ, tính cả cánh',
        'Tủ đặt cạnh nhau thì sát nhau',
        'Cánh cách thùng tủ 2mm',
        'Cánh hở với nhau tổng 3mm, hở với mép ngoài 1,5mm',
        'Tên bộ phận tiếng Việt có dấu, dấu nối -, mã tủ trước, số thứ tự dạng Đợt 1',
        'Chỉ có 1 ván cùng loại thì không đánh số: Bếp Dưới-Đợt, Bếp Dưới-Cánh',
        'Hậu: độ dày theo lệnh; không nói thì 10mm, tủ bếp 3mm; hay dùng 10 và 17',
        'Hậu có 3 kiểu lắp: áp sau phủ kín, lọt lòng, soi rãnh sâu 7mm; lọt lòng và soi rãnh cách mép sau 10mm',
        'Chiều sâu phủ bì tính cả cánh và hậu',
        'Không nói kiểu lắp hậu thì mặc định soi rãnh',
        'Gọi là Nắp (không phải Nóc). Nắp và đáy là tấm liền, dày theo ván yêu cầu, mặc định 17',
        'Nắp/đáy có 2 kiểu: hông bao nắp/đáy (mặc định) hoặc nắp/đáy phủ lên hông',
        'Mặc định chừa len chân 100mm; nắp/đáy mặc định không lùi so với mép trước',
        'Đáy phủ hông thì hạ sát sàn, không len chân',
        'Len chân trước chỉ lùi khi anh yêu cầu; len chân giữa cao bằng trước/sau; không tag/vật liệu riêng; mặc định không len chân hông',
        'Nhiều tủ sát nhau: ngoài len chân riêng từng tủ còn 1 lớp Len chân ngoài chạy suốt dãy, mỗi tấm tối đa 2400, chia đều',
        'Len chân ngoài áp sát ngay trước len chân từng tủ; len tủ lùi thì len ngoài lùi theo. Tên theo tủ đầu dãy: Bếp Dưới-Len chân ngoài 1',
        'Len chân tủ lùi vào thì khấu góc trước-dưới của 2 hông',
        'Có len chân thì hậu trùm đáy: đáy dừng ở mặt trước hậu, hậu phủ hết xuống tới sàn (che len chân)',
        'Hông bao đáy: len chân trước lùi bằng mép đáy, len chân sau sát hậu; tủ phủ bì >= 600 thêm 1 len chân giữa vuông góc, mỗi 300 thêm 1, chia đều',
        'Mã tủ là tên anh nêu khi ra lệnh, ví dụ Bếp Dưới thì ván là Bếp Dưới-Hông trái'
      ],
      'version' => 1
    }.freeze

    # Nạp lại plugin thì đọc lại profile để gộp các mặc định mới (tên bộ phận mới...)
    @data = nil

    module_function

    def file
      Config.path('style_profile.json')
    end

    def load
      @data ||= if File.exist?(file)
                  deep_merge(DEFAULT, JSON.parse(File.read(file, encoding: 'UTF-8')))
                else
                  JSON.parse(JSON.generate(DEFAULT))
                end
    rescue JSON::ParserError
      @data = JSON.parse(JSON.generate(DEFAULT))
    end

    def save(data)
      data['version'] = data['version'].to_i + 1
      File.write(file, JSON.pretty_generate(data), encoding: 'UTF-8')
      @data = data
    end

    def get(path)
      path.to_s.split('.').reduce(load) { |h, k| h.is_a?(Hash) ? h[k] : nil }
    end

    # path dạng "naming.parts.left" ; value bất kỳ JSON
    def set(path, value)
      data = load
      keys = path.to_s.split('.')
      last = keys.pop
      node = keys.reduce(data) { |h, k| h[k] ||= {} }
      node[last] = value
      save(data)
    end

    def add_rule(text)
      data = load
      data['rules'] << text unless data['rules'].include?(text)
      save(data)
    end

    # n: số thứ tự khi có nhiều ván cùng loại (nil = chỉ 1 ván)
    def part_name(code, part, n = nil)
      label = get("naming.parts.#{part}") || DEFAULT.dig('naming', 'parts', part.to_s) || part.to_s
      label = (get('naming.number') || '{part}{n}').to_s.gsub('{part}', label).gsub('{n}', n.to_s) if n
      get('naming.part').to_s.gsub('{code}', code.to_s).gsub('{part}', label)
    end

    def cabinet_name(code)
      get('naming.cabinet').to_s.gsub('{code}', code.to_s)
    end

    def deep_merge(a, b)
      a.merge(b) { |_, x, y| x.is_a?(Hash) && y.is_a?(Hash) ? deep_merge(x, y) : y }
    end
  end
end

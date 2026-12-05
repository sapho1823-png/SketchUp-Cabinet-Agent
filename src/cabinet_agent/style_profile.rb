require 'json'

module CabinetAgent
  # Hồ sơ phong cách vẽ của anh Phong. Agent tự cập nhật từ quan sát, anh sửa được trong tab "Phong cách".
  module StyleProfile
    DEFAULT = {
      'units' => 'mm',
      'thickness' => 17,
      'back_thickness' => 8,
      'back_inset' => 0,
      'door_gap' => 2,
      'naming' => {
        'cabinet' => '{code}',
        'part' => '{code}_{part}',
        'parts' => {
          'left' => 'HT', 'right' => 'HP', 'top' => 'NOC', 'bottom' => 'DAY',
          'back' => 'HAU', 'shelf' => 'DOT', 'door' => 'CANH', 'divider' => 'VACH'
        }
      },
      'tags' => { 'carcass' => 'THUNG', 'door' => 'CANH', 'back' => 'HAU' },
      'materials' => { 'carcass' => 'MDF_Trang', 'door' => 'MDF_Trang', 'back' => 'HDF' },
      'rules' => [],
      'version' => 1
    }.freeze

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

    def part_name(code, part)
      abbr = get("naming.parts.#{part}") || part.to_s.upcase
      get('naming.part').to_s.gsub('{code}', code.to_s).gsub('{part}', abbr)
    end

    def cabinet_name(code)
      get('naming.cabinet').to_s.gsub('{code}', code.to_s)
    end

    def deep_merge(a, b)
      a.merge(b) { |_, x, y| x.is_a?(Hash) && y.is_a?(Hash) ? deep_merge(x, y) : y }
    end
  end
end

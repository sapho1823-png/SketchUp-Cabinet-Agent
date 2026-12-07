module CabinetAgent
  # Chọn model theo việc để tiết kiệm token. Router dùng luật từ khóa (miễn phí, không gọi API).
  module Router
    MODELS = {
      'haiku'  => { id: 'claude-haiku-5-5',  effort: 'low' },
      'sonnet' => { id: 'claude-sonnet-5-5', effort: 'medium' },
      'opus'   => { id: 'claude-opus-5-5',   effort: 'high' }
    }.freeze

    LIGHT = /đặt tên|đổi tên|rename|tag|layer|màu|vật liệu|material|xóa|ẩn|hiện|đọc|liệt kê|kiểm tra tên/i
    HEAVY = /cả bộ|bộ bếp|tủ bếp|tủ góc|góc l|chữ l|chữ u|phương án|bố trí|layout|toàn bộ|cả phòng|thiết kế lại/i

    module_function

    # failures: số lần tool lỗi liên tiếp trong lượt hiện tại
    # images: số ảnh kèm theo; đọc ảnh để vẽ theo cần ít nhất Sonnet
    def pick(text, failures: 0, images: 0)
      lock = Config['model_lock'].to_s
      return MODELS[lock] if MODELS.key?(lock)
      return MODELS['opus'] if failures >= 2
      return MODELS['sonnet'] if images.to_i.positive? && text !~ HEAVY
      return MODELS['opus'] if text =~ HEAVY
      return MODELS['haiku'] if text =~ LIGHT && text.length < 160
      MODELS['sonnet']
    end

    def name_of(model_id)
      MODELS.find { |_, v| v[:id] == model_id }&.first || model_id
    end
  end
end

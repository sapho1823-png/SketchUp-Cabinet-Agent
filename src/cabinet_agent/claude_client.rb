require 'json'

module CabinetAgent
  # Gọi Anthropic Messages API bằng Sketchup::Http::Request (bất đồng bộ, không treo SketchUp).
  # Dùng HTTP trực tiếp vì Ruby nhúng trong SketchUp không cài gem SDK ổn định khi đóng gói .rbz.
  module ClaudeClient
    URL = 'https://api.anthropic.com/v1/messages'.freeze
    API_VERSION = '2026-10-21'.freeze
    FALLBACK_BETA = 'server-side-fallback-2026-07-01'.freeze
    # Model không hỗ trợ fallback phía server
    NO_FALLBACK = ['claude-haiku-5-5'].freeze

    @pending ||= [] # giữ tham chiếu để request không bị GC trước khi trả về

    module_function

    # body: Hash theo Messages API. Gọi block với (response_hash, error_string)
    def post(body, &callback)
      key = Config['api_key'].to_s
      return callback.call(nil, 'Chưa có API key. Mở tab Cài đặt để nhập.') if key.empty?

      body = body.dup
      headers = {
        'content-type' => 'application/json',
        'x-api-key' => key,
        'anthropic-version' => API_VERSION
      }
      unless NO_FALLBACK.include?(body[:model])
        headers['anthropic-beta'] = FALLBACK_BETA
        body[:fallbacks] = 'default'
      end

      req = Sketchup::Http::Request.new(URL, Sketchup::Http::POST)
      req.headers = headers
      req.body = JSON.generate(body)
      @pending << req
      req.start do |request, response|
        @pending.delete(request)
        handle(response, &callback)
      end
    rescue StandardError => e
      callback.call(nil, "Lỗi gửi request: #{e.message}")
    end

    def handle(response)
      data = JSON.parse(response.body.to_s)
      if response.status_code != 200
        msg = data.dig('error', 'message') || response.body
        yield nil, "API #{response.status_code}: #{msg}"
      else
        yield data, nil
      end
    rescue JSON::ParserError
      yield nil, "Phản hồi không hợp lệ (HTTP #{response.status_code})"
    end
  end
end

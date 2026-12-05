# Kiểm thử phần không cần SketchUp: router, style profile, config
require 'minitest/autorun'
require 'tmpdir'
ENV['APPDATA'] = Dir.mktmpdir
module CabinetAgent; PLUGIN_DIR = File.expand_path('../src/cabinet_agent', __dir__); VERSION = 'test'; end
%w[config style_profile router].each { |f| require File.join(CabinetAgent::PLUGIN_DIR, f) }

class TestCore < Minitest::Test
  include CabinetAgent

  def test_router
    assert_equal 'claude-haiku-5-5', Router.pick('đổi tên group này thành HT_TB1')[:id]
    assert_equal 'claude-opus-5-5', Router.pick('lên phương án cả bộ bếp chữ L')[:id]
    assert_equal 'claude-sonnet-5-5', Router.pick('vẽ tủ rộng 800 cao 720 sâu 560')[:id]
    assert_equal 'claude-opus-5-5', Router.pick('vẽ tủ', failures: 2)[:id]
  end

  def test_router_lock
    Config.save('model_lock' => 'haiku')
    assert_equal 'claude-haiku-5-5', Router.pick('lên phương án cả bộ bếp')[:id]
  ensure
    Config.save('model_lock' => 'auto')
  end

  def test_naming_and_update
    assert_equal 'TB1_HT', StyleProfile.part_name('TB1', 'left')
    StyleProfile.set('naming.part', '{part}-{code}')
    StyleProfile.set('naming.parts.left', 'HONG_T')
    assert_equal 'HONG_T-TB1', StyleProfile.part_name('TB1', 'left')
    StyleProfile.add_rule('Ván hậu luôn 8mm')
    assert_includes StyleProfile.load['rules'], 'Ván hậu luôn 8mm'
  end

  def test_key_masked
    Config.save('api_key' => 'sk-ant-abcdef1234')
    assert_equal '••••1234', Config.public_view['api_key']
  end
end

class TestMode < Minitest::Test
  include CabinetAgent

  def test_mode_hint
    Config.save('mode' => 'train')
    assert Config.train?
    assert_match(/HỌC/, Config.mode_hint)
    Config.save('mode' => 'work')
    refute Config.train?
    assert_match(/LÀM VIỆC/, Config.mode_hint)
  end
end

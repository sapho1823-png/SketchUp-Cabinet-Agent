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
    assert_equal 'TB1-Hông trái', StyleProfile.part_name('TB1', 'left')
    assert_equal 'TB1-Đợt 2', StyleProfile.part_name('TB1', 'shelf', 2)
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

module Geom; end
require File.join(CabinetAgent::PLUGIN_DIR, 'builder')
class TestLayout < Minitest::Test
  B = CabinetAgent::Builder
  def test_two_doors
    l = B.door_layout(800, 720, 2, 1.5, 3)
    assert_in_delta 1.5, l[0][0]
    assert_in_delta 397.0, l[0][2]   # (800 - 3 - 3) / 2
    assert_in_delta 1.5 + 397 + 3, l[1][0]
    assert_in_delta 800 - 1.5, l[1][0] + l[1][2]
    assert_in_delta 717.0, l[0][3]
  end

  def test_depth_includes_door
    c = B.carcass_depth(560, 2, 17, 2, true)
    assert_in_delta 541.0, c[:carcass]
    assert_in_delta 19.0, c[:front]
    assert_in_delta 560.0, B.carcass_depth(560, 0, 17, 2, true)[:carcass]
  end
end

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

class TestBack < Minitest::Test
  B = CabinetAgent::Builder
  def test_overlay
    l = B.back_layout(800, 720, 541, 17, 10, 'overlay', 10, 7)
    assert_equal [0, 531, 0, 800, 10, 720], l[:back]
    assert_equal [0, 531, 100, 800, 10, 620], B.back_layout(800, 720, 541, 17, 10, 'overlay', 10, 7, 100)[:back]
    assert_equal 531, l[:side_d]
  end

  def test_inset
    l = B.back_layout(800, 720, 541, 17, 10, 'inset', 10, 7)
    assert_equal [17, 521, 17, 766, 10, 686], l[:back]
    assert_equal 541, l[:side_d]
    assert_equal 521, l[:inner_d]
  end

  def test_groove
    l = B.back_layout(800, 720, 541, 17, 3, 'groove', 10, 7)
    assert_equal [10, 528, 10, 780, 3, 700], l[:back]
  end

  def test_default_back_by_name
    assert_equal 3, B.default_back_thickness('Bếp Dưới')
    assert_equal 10, B.default_back_thickness('Tủ áo')
  end
end

class TestCarcass < Minitest::Test
  B = CabinetAgent::Builder
  def test_inside_with_plinth
    l = B.carcass_layout(800, 720, 541, 17, 'inside', 'inside', 100, 0).to_h
    assert_equal [0, 0, 0, 17, 541, 720], l['left']
    assert_equal [17, 0, 100, 766, 541, 17], l['bottom']
    assert_equal [17, 0, 703, 766, 541, 17], l['top']
  end

  def test_overlay_top_bottom
    l = B.carcass_layout(800, 720, 541, 17, 'overlay', 'overlay', 100, 20).to_h
    assert_equal [0, 0, 117, 17, 541, 586], l['left']
    assert_equal [0, 20, 100, 800, 521, 17], l['bottom']
    assert_equal [0, 20, 703, 800, 521, 17], l['top']
  end

  def test_groove_back_with_plinth
    b = B.back_layout(800, 720, 541, 17, 10, 'groove', 10, 7, 100)[:back]
    assert_equal [10, 521, 110, 780, 10, 600], b # lòng 117..703 = 586, +14 rãnh
  end
end

class TestPlinth < Minitest::Test
  B = CabinetAgent::Builder
  def mids(w, basis = 'overall') = B.plinth_layout(w, 17, 100, 0, 521, basis: basis).count { |p, _, _| p == 'plinth_mid' }

  def test_mid_count_overall
    assert_equal 0, mids(599)
    assert_equal 1, mids(600)
    assert_equal 1, mids(899)
    assert_equal 2, mids(900)
    assert_equal 3, mids(1200)
  end

  def test_mid_count_inner
    assert_equal 0, mids(600, 'inner')
    assert_equal 1, mids(634, 'inner')
  end

  def test_positions
    l = B.plinth_layout(934, 17, 100, 0, 521)
    front = l.find { |p, _, _| p == 'plinth_front' }[2]
    back = l.find { |p, _, _| p == 'plinth_back' }[2]
    assert_equal [17, 0, 0, 900, 17, 100], front
    assert_equal [17, 504, 0, 900, 17, 100], back
    m = l.select { |p, _, _| p == 'plinth_mid' }.map { |_, n, b| [n, b[0], b[1], b[4]] }
    assert_equal [[1, 317 - 8.5, 17, 487], [2, 617 - 8.5, 17, 487]], m # 934 phủ bì -> 2 chân
  end

  def test_no_plinth
    assert_empty B.plinth_layout(800, 17, 0, 0, 521)
  end
end

class TestBackCoverBottom < Minitest::Test
  B = CabinetAgent::Builder
  def test_groove_cover_bottom
    l = B.back_layout(1200, 2000, 581, 17, 10, 'groove', 10, 7, 100, cover_bottom: true, to_floor: false)
    assert_equal [10, 561, 100, 1180, 10, 1890], l[:back] # z 100 -> 1990 (ăn rãnh nắp 7)
    f = B.back_layout(1200, 2000, 581, 17, 10, 'groove', 10, 7, 100, cover_bottom: true)
    assert_equal [10, 561, 0, 1180, 10, 1990], f[:back] # tới sàn
    assert_equal 561, l[:bottom_d]
    c = B.carcass_layout(1200, 2000, l[:side_d], 17, 'inside', 'inside', 100, 0, bottom_d: l[:bottom_d]).to_h
    assert_equal [17, 0, 100, 1166, 561, 17], c['bottom']
  end
end

class TestOuterPlinth < Minitest::Test
  B = CabinetAgent::Builder
  def test_split_at_cabinet_sides
    pcs = B.outer_plinth_pieces([[900, 1800, 'D2'], [0, 900, 'D1'], [1800, 2700, 'D3'], [3000, 3600, 'E']], 2400)
    assert_equal [[0, 1800, %w[D1 D2]], [1800, 900, %w[D3]], [3000, 600, %w[E]]], pcs
  end

  def test_exact_limit
    assert_equal [[0, 2400, %w[A B]]], B.outer_plinth_pieces([[0, 1200, 'A'], [1200, 2400, 'B']], 2400)
  end

  def test_long_single_cabinet
    pcs = B.outer_plinth_pieces([[0, 600, 'A'], [600, 3600, 'B']], 2400)
    assert_equal [[0, 600, %w[A]], [600, 1500.0, %w[B]], [2100.0, 1500.0, %w[B]]], pcs
  end
end

class TestNotch < Minitest::Test
  B = CabinetAgent::Builder
  def test_notch_profile
    assert_equal [[69, 0], [600, 0], [600, 2000], [19, 2000], [19, 100], [69, 100]], B.notched_side_profile(19, 581, 0, 2000, 50, 100)
    assert_equal 4, B.notched_side_profile(19, 581, 0, 2000, 0, 100).size
  end
end

class TestTopRail < Minitest::Test
  B = CabinetAgent::Builder
  def test_front_only_default
    l = B.top_rail_layout(1200, 2000, 17, 50, 0, 573)
    assert_equal [['top_rail_front', nil, [17, 0, 1950, 1166, 17, 50]]], l
  end

  def test_front_back_mid
    l = B.top_rail_layout(1200, 2000, 17, 50, 0, 573, parts: %w[front back mid])
    assert_equal %w[top_rail_front top_rail_back top_rail_mid top_rail_mid top_rail_mid], l.map(&:first)
    assert(l.all? { |_, _, b| b[2] == 1950 && b[5] == 50 })
  end

  def test_none
    assert_empty B.top_rail_layout(1200, 2000, 17, 0, 0, 573)
  end

  def test_top_lowered_sides_full
    c = B.carcass_layout(1200, 2000, 590, 17, 'inside', 'inside', 100, 0, top_rail: 50).to_h
    assert_equal 1933, c['top'][2]
    assert_equal 2000, c['left'][2] + c['left'][5]
  end

  def test_side_profile_both_notches
    pr = B.side_profile(0, 590, 0, 2000, bottom: [50, 100], top: [30, 50])
    assert_equal [[50, 0], [590, 0], [590, 2000], [30, 2000], [30, 1950], [0, 1950], [0, 100], [50, 100]], pr
    assert_equal B.notched_side_profile(0, 590, 0, 2000, 50, 100), B.side_profile(0, 590, 0, 2000, bottom: [50, 100])
  end
end

class TestShelf < Minitest::Test
  B = CabinetAgent::Builder
  def test_even_with_rail
    l = B.shelf_layout(1200, 17, 1, 117, 1983, 573)
    assert_equal ['shelf', nil, [17, 0, 1041.5, 1166, 573, 17]], l[0]
    assert_equal ['shelf_rail', nil, [17, 0, 991.5, 1166, 17, 50]], l[1]
  end

  def test_no_rail_under_600
    l = B.shelf_layout(633, 17, 2, 117, 703, 373)
    assert_equal %w[shelf shelf], l.map(&:first)
    l = B.shelf_layout(634, 17, 1, 117, 703, 373)
    assert_equal %w[shelf shelf_rail], l.map(&:first)
  end

  def test_gaps_and_setback
    l = B.shelf_layout(500, 17, 2, 117, 1983, 573, setback: 20, gaps: [300, 400])
    assert_equal [[17, 20, 417, 466, 553, 17], [17, 20, 834, 466, 553, 17]], l.map(&:last)
  end
end

class TestDivider < Minitest::Test
  B = CabinetAgent::Builder
  def test_doors_even_dividers_follow
    l = B.divider_layout(1200, 17, count: 1, doors: 2)
    assert_equal [[591.5, 17.0, false]], l[:dividers]
    assert_equal [[0.0, 1200.0, 2]], l[:door_segments]
  end

  def test_even_clear_when_doors_not_multiple
    l = B.divider_layout(1200, 17, count: 2, doors: 2)
    clear = (1166 - 34) / 3.0
    assert_in_delta clear, l[:bays][0][1] - l[:bays][0][0], 1e-6
    assert_in_delta clear, l[:bays][2][1] - l[:bays][2][0], 1e-6
  end

  def test_gaps_doors_follow_bays
    l = B.divider_layout(1200, 17, gaps: [400], doors: 3)
    assert_equal [[417.0, 17.0, false]], l[:dividers]
    assert_equal [[0.0, 425.5, 1], [425.5, 1200.0, 2]], l[:door_segments]
    assert_equal [[17.0, 417.0], [434.0, 1183.0]], l[:bays]
  end

  def test_double
    l = B.divider_layout(1200, 17, gaps: [400], double: true)
    assert_equal [[417.0, 34.0, true]], l[:dividers]
    assert_equal [[17.0, 417.0], [451.0, 1183.0]], l[:bays]
  end
end

class TestTier < Minitest::Test
  B = CabinetAgent::Builder
  def test_even
    l = B.tier_layout(117, 1983, 17, count: 1, door_lo: 100, door_hi: 2000)
    assert_equal [1041.5], l[:tiers]
    assert_equal [[117.0, 1041.5], [1058.5, 1983.0]], l[:cells]
    assert_equal [[100.0, 1050.0], [1050.0, 2000.0]], l[:door_rows]
  end

  def test_gaps
    l = B.tier_layout(117, 1983, 17, gaps: [800])
    assert_equal [917.0], l[:tiers]
    assert_equal [[117.0, 917.0], [934.0, 1983.0]], l[:cells]
  end

  def test_none
    l = B.tier_layout(117, 1983, 17, door_lo: 100, door_hi: 2000)
    assert_equal [[100.0, 2000.0]], l[:door_rows]
    assert_equal [[117.0, 1983.0]], l[:cells]
  end
end

class TestTierDouble < Minitest::Test
  def test_double
    l = CabinetAgent::Builder.tier_layout(117, 1983, 17, gaps: [800], double: true, door_lo: 100, door_hi: 2000)
    assert_equal [917.0], l[:tiers]
    assert_equal [[117.0, 917.0], [951.0, 1983.0]], l[:cells]
    assert_equal [[100.0, 934.0], [934.0, 2000.0]], l[:door_rows]
  end
end

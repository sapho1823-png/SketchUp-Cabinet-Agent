require 'sketchup.rb'

module CabinetAgent
  %w[config style_profile claude_client router builder tools learner codex_bridge claude_code_bridge agent updater ui_panel].each do |f|
    require File.join(PLUGIN_DIR, f)
  end

  unless file_loaded?(__FILE__)
    menu = UI.menu('Extensions').add_submenu('Cabinet Agent')
    menu.add_item('Mở khung chat') { UIPanel.show }
    mode_item = menu.add_item('Chế độ học (train)') { UIPanel.set_mode(Config.train? ? 'work' : 'train') }
    menu.set_validation_proc(mode_item) { Config.train? ? MF_CHECKED : MF_UNCHECKED }
    menu.add_item('Kiểm tra cập nhật') { Updater.check_and_prompt }

    cmd = UI::Command.new('Cabinet Agent') { UIPanel.show }
    cmd.tooltip = 'Mở Cabinet Agent'
    cmd.status_bar_text = 'Chat với agent vẽ tủ'
    icon = File.join(PLUGIN_DIR, 'ui', 'icon.svg')
    cmd.small_icon = cmd.large_icon = icon if File.exist?(icon)
    tb = UI::Toolbar.new('Cabinet Agent')
    tb.add_item(cmd)
    tb.restore

    Learner.start
    # Tự kiểm tra bản mới sau khi SketchUp mở xong (im lặng nếu không có gì mới)
    if Config['auto_update_check'] && Updater.available?
      UI.start_timer(15, false) { Updater.check_and_prompt(silent_if_none: true) }
    end
    file_loaded(__FILE__)
  end
end

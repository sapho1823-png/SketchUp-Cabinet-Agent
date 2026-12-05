require 'sketchup.rb'

module CabinetAgent
  %w[config style_profile claude_client router builder tools learner codex_bridge agent ui_panel].each do |f|
    require File.join(PLUGIN_DIR, f)
  end

  unless file_loaded?(__FILE__)
    menu = UI.menu('Extensions').add_submenu('Cabinet Agent')
    menu.add_item('Mở khung chat') { UIPanel.show }

    cmd = UI::Command.new('Cabinet Agent') { UIPanel.show }
    cmd.tooltip = 'Mở Cabinet Agent'
    cmd.status_bar_text = 'Chat với agent vẽ tủ'
    icon = File.join(PLUGIN_DIR, 'ui', 'icon.svg')
    cmd.small_icon = cmd.large_icon = icon if File.exist?(icon)
    tb = UI::Toolbar.new('Cabinet Agent')
    tb.add_item(cmd)
    tb.restore

    Learner.start
    file_loaded(__FILE__)
  end
end

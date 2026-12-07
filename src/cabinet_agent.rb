# Loader cho extension Cabinet Agent (SketchUp 2021+)
require 'sketchup.rb'
require 'extensions.rb'

module CabinetAgent
  VERSION = '0.12.2'.freeze
  PLUGIN_DIR = File.join(File.dirname(__FILE__), 'cabinet_agent')

  unless file_loaded?(__FILE__)
    ext = SketchupExtension.new('Cabinet Agent', File.join(PLUGIN_DIR, 'main'))
    ext.description = 'Agent Claude vẽ tủ nội thất, tự học phong cách và đặt tên group.'
    ext.version = VERSION
    ext.creator = 'Phong'
    Sketchup.register_extension(ext, true)
    file_loaded(__FILE__)
  end
end

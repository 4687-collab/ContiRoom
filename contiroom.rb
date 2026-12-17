# 콘티룸 (ContiRoom) - SketchUp 안에서 AI와 채팅하며 웹툰 배경을 만드는 확장
require 'sketchup.rb'
require 'extensions.rb'

module ContiRoom
  VERSION = '0.5.5'.freeze
  unless file_loaded?(__FILE__)
    ext = SketchupExtension.new('콘티룸 ContiRoom', 'contiroom/main')
    ext.description = '말로 만드는 웹툰 배경. AI(Claude Code 또는 Codex)와 채팅하며 SketchUp 모델을 만듭니다.'
    ext.version = VERSION
    ext.creator = 'ContiRoom'
    Sketchup.register_extension(ext, true)
    file_loaded(__FILE__)
  end
end

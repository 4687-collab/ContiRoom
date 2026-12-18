# 웹툰 작업용 기능: 컷 저장/내보내기, 인물 더미, 시간대, 소품 보관함, 모델 정리, 프로젝트 스타일.
require 'json'
require 'fileutils'
require 'tmpdir'
require File.join(__dir__, 'i18n')

module ContiRoom
  # 스케치업을 껐다 켜도 남아야 하는 데이터(프로젝트 스타일, 소품)를 두는 곳.
  module Store
    def self.utf8(str)
      str.to_s.encode('UTF-8')
    rescue StandardError
      str.to_s.dup.force_encoding('UTF-8')
    end

    def self.dir
      home = utf8(ENV['HOME'] || ENV['USERPROFILE'] || Dir.pwd)
      base = if ENV['APPDATA'] && !ENV['APPDATA'].empty?
               utf8(ENV['APPDATA'])
             elsif RUBY_PLATFORM =~ /darwin/
               File.join(home, 'Library', 'Application Support')
             else
               home
             end
      path = File.join(base.tr('\\', '/'), 'ContiRoom')
      old = File.join(base.tr('\\', '/'), 'ChatModeler') # 이름을 바꾸기 전(0.4 이하)의 폴더
      if !File.directory?(path) && File.directory?(old)
        begin
          FileUtils.cp_r(old, path)
        rescue StandardError
          nil
        end
      end
      FileUtils.mkdir_p(path)
      path
    end

    def self.props_dir
      path = File.join(dir, 'props')
      FileUtils.mkdir_p(path)
      path
    end

    def self.projects_file
      File.join(dir, 'projects.json')
    end

    PROJECT_FIELDS = %w[country era mood detail ratio line style].freeze

    # { "프로젝트 이름" => { "country" => .., "era" => .., "mood" => .., "detail" => .., "ratio" => .., "line" => .., "style" => .. } }
    def self.projects
      data = JSON.parse(File.read(projects_file, encoding: 'UTF-8'))
      return {} unless data.is_a?(Hash)
      out = {}
      data.each do |name, value|
        value = { 'style' => value.to_s } unless value.is_a?(Hash) # 0.3 형식
        out[name] = {}
        PROJECT_FIELDS.each { |f| out[name][f] = value[f].to_s }
      end
      out
    rescue StandardError
      {}
    end

    # fields 에 들어 있는 항목만 바꾼다.
    def self.save_project(name, fields)
      all = projects
      current = all[name] || {}
      PROJECT_FIELDS.each { |f| current[f] = (fields.key?(f) ? fields[f] : current[f]).to_s }
      all[name] = current
      File.open(projects_file, 'w:UTF-8') { |f| f.write(JSON.pretty_generate(all)) }
    end

    # ---------- 모델 파일별 대화 기록 ----------

    def self.chat_file(model_path)
      dir_path = File.join(dir, 'chats')
      FileUtils.mkdir_p(dir_path)
      File.join(dir_path, "#{utf8(model_path).downcase.tr('\\', '/').unpack('U*').inject(5381) { |h, c| (h * 33 + c) & 0xffffffffffff }.to_s(36)}.json")
    end

    def self.load_chat(model_path)
      return nil if model_path.to_s.empty?
      data = JSON.parse(File.read(chat_file(model_path), encoding: 'UTF-8'))
      data.is_a?(Hash) ? data : nil
    rescue StandardError
      nil
    end

    def self.save_chat(model_path, data)
      return if model_path.to_s.empty?
      File.open(chat_file(model_path), 'w:UTF-8') { |f| f.write(JSON.generate(ContiRoom.clean(data))) }
    rescue StandardError
      nil
    end

    def self.delete_chat(model_path)
      return if model_path.to_s.empty?
      File.delete(chat_file(model_path)) if File.exist?(chat_file(model_path))
    rescue StandardError
      nil
    end

    def self.safe_name(name)
      name.to_s.gsub(%r{[\\/:*?"<>|\x00-\x1f]}, '').strip[0, 60].to_s
    end
  end

  # 레이어가 나뉜 PSD 를 쓴다(8비트 RGB, PackBits 압축). 입력은 같은 크기의 BMP 들.
  module Psd
    # [너비, 높이, [R, G, B] 각 채널의 행 배열(위 → 아래)]
    def self.read_bmp(path)
      data = File.binread(path)
      raise 'BMP 파일이 아닙니다.' unless data[0, 2] == 'BM'
      offset = data[10, 4].unpack('V').first
      width, height = data[18, 8].unpack('l<l<')
      bpp = data[28, 2].unpack('v').first
      raise "지원하지 않는 BMP 형식입니다 (#{bpp}비트)." unless [24, 32].include?(bpp)
      top_down = height < 0
      height = height.abs
      step = bpp / 8
      stride = ((bpp * width + 31) / 32) * 4
      gap = 'x' * (step - 1)
      patterns = [2, 1, 0].map { |c| ('x' * c) + (['C'] * width).join(gap) } # BGR → R, G, B
      channels = [[], [], []]
      height.times do |y|
        row = data[offset + stride * (top_down ? y : height - 1 - y), width * step]
        3.times { |c| channels[c] << row.unpack(patterns[c]).pack('C*') }
      end
      [width, height, channels]
    end

    RUN = /(.)\1{2,127}/mn.freeze
    LITERAL = /(?:(.)(?!\1\1)){1,128}/mn.freeze

    def self.packbits(row)
      out = ''.b
      pos = 0
      len = row.bytesize
      while pos < len
        if (m = RUN.match(row, pos)) && m.begin(0) == pos
          out << [257 - m[0].bytesize].pack('C') << m[1]
          pos += m[0].bytesize
        else
          stop = m ? m.begin(0) : len
          chunk = row[pos, [stop - pos, 128].min]
          out << [chunk.bytesize - 1].pack('C') << chunk
          pos += chunk.bytesize
        end
      end
      out
    end

    # 채널 하나: [행 길이 표, 압축된 데이터]
    def self.encode(rows)
      packed = rows.map { |r| packbits(r) }
      [packed.map(&:bytesize).pack('n*'), packed.join]
    end

    def self.pad(str, multiple)
      extra = (multiple - str.bytesize % multiple) % multiple
      str + ("\0" * extra)
    end

    # layers: [[이름, 영문 이름, 블렌드 키, bmp 경로], ...] 아래 레이어부터
    def self.write(path, layers)
      images = layers.map { |_n, _a, _b, bmp| read_bmp(bmp) }
      width, height = images.first[0, 2]
      raise '레이어 크기가 서로 다릅니다.' unless images.all? { |w, h, _c| w == width && h == height }
      records = ''.b
      pixels = ''.b
      layers.each_with_index do |(name, ascii, blend, _bmp), i|
        encoded = images[i][2].map { |rows| encode(rows) }
        records << [0, 0, height, width, 3].pack('NNNNn')
        encoded.each_with_index { |(table, data), c| records << [c, 2 + table.bytesize + data.bytesize].pack('nN') }
        unicode = name.encode('UTF-16BE').b
        luni = [unicode.bytesize / 2].pack('N') + unicode
        luni = pad(luni, 2)
        extra = [0, 0].pack('NN') + pad([ascii.bytesize].pack('C') + ascii, 4) +
                '8BIMluni' + [luni.bytesize].pack('N') + luni
        records << '8BIM' << blend << [255, 0, 0, 0].pack('CCCC') << [extra.bytesize].pack('N') << extra
        encoded.each { |table, data| pixels << [1].pack('n') << table << data }
      end
      info = pad([layers.length].pack('n') + records + pixels, 2)
      section = [info.bytesize].pack('N') + info + [0].pack('N')
      # PSD 미리보기에서도 색 위에 그림자와 선을 곱하기로 합성한다.
      composite = 3.times.map do |channel|
        rows = images.first[2][channel].map(&:dup)
        images.drop(1).each_with_index do |image, index|
          overlay = image[2][channel]
          if layers[index + 1][2] == 'norm'
            rows = overlay.map(&:dup)
            next
          end
          white = "\xff".b * width
          rows.each_with_index do |row, y|
            mask = overlay[y]
            next if mask == white
            width.times do |x|
              v = mask.getbyte(x)
              row.setbyte(x, (row.getbyte(x) * v + 127) / 255) unless v == 255
            end
          end
        end
        encode(rows)
      end
      File.open(path, 'wb') do |f|
        f.write('8BPS' + [1].pack('n') + ("\0" * 6) + [3, height, width, 8, 3].pack('nNNnn'))
        f.write([0].pack('N') + [0].pack('N'))
        f.write([section.bytesize].pack('N') + section)
        f.write([1].pack('n') + composite.map(&:first).join + composite.map(&:last).join)
      end
      path
    end
  end

  module Studio
    FIGURE_MATERIAL = '콘티룸 더미'.freeze
    FIGURE_TAG = '더미'.freeze

    # ---------- 화면 캡처 ----------

    def self.capture(view, width, height, path, antialias = true)
      opts = { filename: path, width: width.round, height: height.round, antialias: antialias }
      opts[:compression] = 0.85 if path =~ /\.jpe?g\z/i
      view.write_image(opts) && File.exist?(path)
    end

    # 컷 비율(가로/세로). 비율이 정해져 있지 않으면 스케치업 창의 비율.
    def self.aspect_of(view, cam = nil)
      ratio = (cam || view.camera).aspect_ratio.to_f
      ratio > 0 ? ratio : view.vpwidth.to_f / [view.vpheight, 1].max
    end

    # 긴 변이 size 인 [너비, 높이]
    def self.frame_size(ratio, size)
      ratio >= 1 ? [size, size / ratio] : [size * ratio, size]
    end

    def self.point_mm(arr)
      Geom::Point3d.new(*arr.first(3).map { |v| v.to_f.mm })
    end

    def self.camera(eye_mm, target_mm, fov = nil, current = nil)
      eye = point_mm(eye_mm)
      target = point_mm(target_mm)
      up = (target - eye).parallel?(Z_AXIS) ? Y_AXIS : Z_AXIS
      fov = fov.to_f
      fov = current && current.perspective? ? current.fov : 35.0 if fov <= 0
      cam = Sketchup::Camera.new(eye, target, up, true, [[fov, 10.0].max, 110.0].min)
      cam.aspect_ratio = current.aspect_ratio if current
      cam
    end

    # ---------- 컷 비율 ----------

    # "16:9", "3:4", "0.5" → 0.0 보다 큰 가로/세로 값. "free" 나 빈 값 → 0.0 (창 비율 그대로)
    def self.parse_ratio(text)
      text = text.to_s.strip
      return 0.0 if text.empty? || text == 'free'
      if text =~ /\A(\d+(?:\.\d+)?)\s*[:x\/]\s*(\d+(?:\.\d+)?)\z/
        w = Regexp.last_match(1).to_f
        h = Regexp.last_match(2).to_f
        raise "컷 비율을 읽지 못했습니다: #{text}" if w <= 0 || h <= 0
        ratio = w / h
      elsif text.match?(/\A(?:\d+(?:\.\d+)?|\.\d+)\z/)
        ratio = text.to_f
      end
      raise "컷 비율을 읽지 못했습니다: #{text}" unless ratio && ratio.finite? && ratio > 0
      [[ratio, 0.2].max, 5.0].min
    end

    # 화면에 그 비율의 틀(회색 띠)이 보이게 한다.
    def self.set_aspect(text)
      view = Sketchup.active_model.active_view
      view.camera.aspect_ratio = parse_ratio(text)
      view.invalidate
    end

    # ---------- 컷(장면) ----------

    def self.save_cut(name, eye_mm, target_mm, fov, aspect = nil)
      model = Sketchup.active_model
      view = model.active_view
      name = Store.safe_name(name)
      name = "컷 #{model.pages.count + 1}" if name.empty?
      model.start_operation("컷 저장: #{name}", true)
      view.camera = camera(eye_mm, target_mm, fov, view.camera) if eye_mm && target_mm
      view.camera.aspect_ratio = parse_ratio(aspect) unless aspect.to_s.strip.empty?
      page = model.pages[name]
      if page
        page.update
      else
        page = model.pages.add(name)
      end
      Movable.remember(page) # 문, 서랍, 조명의 지금 상태를 이 컷에 기억해 둔다
      model.commit_operation
      name
    rescue StandardError
      model.abort_operation
      raise
    end

    # ---------- 선 / 색 / 그림자 레이어 내보내기 ----------

    WHITE = [255, 255, 255].freeze
    COMMON = { 'BackgroundColor' => WHITE, 'DrawHorizon' => false, 'DrawGround' => false,
               'DisplaySketchAxes' => false, 'DisplayWatermarks' => false }.freeze
    LINE_RO = { 'RenderMode' => 1, 'EdgeColorMode' => 1, 'ForegroundColor' => [0, 0, 0],
                'ExtendLines' => false, 'JitterEdges' => false, 'DrawDepthQue' => false }.freeze
    # 선 2종(은선, 프로필) + 색 3종(색, 텍스쳐, 그림자)
    LAYERS = {
      # 은선: 보이는 모서리 선 전부를 같은 굵기로.
      # 원통, 전등갓처럼 둥근 면의 옆 테두리는 부드럽게 처리된 모서리라 모서리 선으로는 안 나온다.
      # 그래서 윤곽선도 굵기 1로 같이 켠다(0.7.1).
      'hidden' => { label: '선_은선', ascii: 'line_hidden', blend: 'mul ', shadows: false,
                    ro: LINE_RO.merge('EdgeDisplayMode' => 1, 'DrawSilhouettes' => true, 'SilhouetteWidth' => 1) },
      # 프로필: 물체의 외곽선만 굵게
      'profile' => { label: '선_프로필', ascii: 'line_profile', blend: 'mul ', shadows: false,
                     ro: LINE_RO.merge('EdgeDisplayMode' => 0, 'DrawSilhouettes' => true) },
      # 색: 텍스쳐 없이 재질의 단색만
      'color' => { label: '색', ascii: 'color', blend: 'norm', shadows: false,
                   ro: { 'RenderMode' => 2, 'Texture' => false, 'EdgeDisplayMode' => 0, 'DrawSilhouettes' => false } },
      'texture' => { label: '텍스쳐', ascii: 'texture', blend: 'norm', shadows: false,
                     ro: { 'RenderMode' => 2, 'Texture' => true, 'EdgeDisplayMode' => 0, 'DrawSilhouettes' => false } },
      'shadow' => { label: '그림자', ascii: 'shadow', blend: 'mul ', shadows: true,
                    ro: { 'RenderMode' => 5, 'EdgeDisplayMode' => 0, 'DrawSilhouettes' => false,
                          'FaceFrontColor' => WHITE, 'FaceBackColor' => WHITE } }
    }.freeze
    # 묶음 이름: 예전 이름 line 도 받는다
    LAYER_GROUPS = { 'line' => %w[hidden profile], 'lines' => %w[hidden profile],
                     'colors' => %w[color texture shadow] }.freeze
    MIN_SIZE = 800
    MAX_SIZE = 6000
    # 선 굵기: 외곽선(프로파일) 두께
    LINE_WEIGHTS = { 'thin' => 1, 'normal' => 2, 'bold' => 4 }.freeze
    PSD_ORDER = %w[color texture shadow hidden profile].freeze # 아래 → 위

    def self.export_dir
      model = Sketchup.active_model
      base = if model.path.to_s.empty?
               File.join(Store.dir, 'cuts')
             else
               File.join(File.dirname(model.path.tr('\\', '/')), "#{File.basename(model.path, '.*')}_컷")
             end
      FileUtils.mkdir_p(base)
      base
    end

    # 파일과 PSD 레이어 이름: 영어 화면이면 영어 이름
    def self.layer_label(layer)
      I18n.en? ? LAYERS[layer][:ascii] : LAYERS[layer][:label]
    end

    def self.apply_options(ro, values)
      keys = ro.keys
      values.each do |key, value|
        next unless keys.include?(key)
        begin
          ro[key] = value.is_a?(Array) ? Sketchup::Color.new(*value) : value
        rescue StandardError
          nil
        end
      end
    end

    # 장면을 직접 선택하면 애니메이션과 스타일 변경이 발생하므로 출력에 필요한 설정만 적용한다.
    SHADOW_KEYS = %w[Latitude Longitude TZOffset DaylightSavings NorthAngle ShadowTime
                     Light Dark DisplayOnGroundPlane DisplayOnAllFaces EdgesCastShadows
                     UseSunForAllShading DisplayShadows].freeze

    def self.apply_visibility(model, saved, page = nil)
      layers = page && page.use_hidden_layers? ? Array(page.layers).map { |layer| [layer, true] }.to_h : nil
      folders = layers && page.respond_to?(:layer_folders) ? Array(page.layer_folders) : nil
      saved.each do |item, visible|
        if item.is_a?(Sketchup::Layer)
          next if item == model.layers[0] || item == model.active_layer
          # Page#layers 는 기본 표시 상태와 다른 태그만 돌려준다.
          visible = (item.page_behavior & 1).zero? != layers.key?(item) if layers
        elsif folders
          visible = !folders.include?(item)
        end
        item.visible = visible if item.visible? != visible
      end
    end

    # View#camera는 뷰를 따라 변하고 clone/dup은 카메라 값을 복사하지 않는다.
    def self.copy_camera(cam)
      copy = Sketchup::Camera.new(cam.eye, cam.target, cam.up, cam.perspective?)
      copy.aspect_ratio = cam.aspect_ratio
      if cam.perspective?
        copy.image_width = cam.image_width if cam.image_width > 0
        copy.fov = cam.fov
      else
        copy.height = cam.height
      end
      copy
    end

    # 장면에서 숨긴 요소와 현재 화면에서 따로 숨긴 요소만 추적한다.
    def self.hidden_snapshot(model, shots)
      pages = {}
      shots.each do |_name, page, _states|
        next unless page
        geo = page.respond_to?(:use_hidden_geometry?) ? page.use_hidden_geometry? : page.use_hidden?
        obj = page.respond_to?(:use_hidden_objects?) ? page.use_hidden_objects? : page.use_hidden?
        next unless geo || obj
        hidden = {}
        Array(page.hidden_entities).each { |ent| hidden[ent] = true if ent.valid? }
        pages[page] = [geo, obj, hidden]
      end
      saved = {}
      return [pages, saved] if pages.empty?
      pages.each_value { |_g, _o, hidden| hidden.each_key { |ent| saved[ent] = ent.hidden? } }
      sets = [model.entities]
      model.definitions.each { |d| sets << d.entities unless d.image? || d.instances.empty? }
      sets.each do |entities|
        entities.each { |ent| saved[ent] = true if ent.is_a?(Sketchup::Drawingelement) && ent.hidden? }
      end
      [pages, saved]
    end

    def self.apply_hidden(saved, flags = nil)
      geo, obj, hidden = flags
      saved.each do |ent, initial|
        next unless ent.valid?
        geometry = ent.is_a?(Sketchup::Face) || ent.is_a?(Sketchup::Edge)
        wanted = (geometry ? geo : obj) ? hidden.key?(ent) : initial
        ent.hidden = wanted if ent.hidden? != wanted
      end
    end

    # opts: 'scope' => 'scenes'(저장된 컷 전부, 없으면 현재 화면) / 'current'
    #       'size' => 긴 변 px, 'layers' => %w[hidden profile color texture shadow], 'line' => thin/normal/bold,
    #       'format' => 'png' / 'psd'
    # 돌려주는 값: [폴더, 파일 이름 배열]
    def self.export_cuts(opts = {})
      model = Sketchup.active_model
      view = model.active_view
      ro = model.rendering_options
      si = model.shadow_info
      psd = opts['format'].to_s == 'psd'
      asked = (opts['layers'].is_a?(Array) ? opts['layers'] : []).map { |l| LAYER_GROUPS[l.to_s] || l.to_s }.flatten
      layers = LAYERS.keys & asked
      layers = LAYERS.keys if layers.empty? || psd
      layers = PSD_ORDER if psd
      size = opts['size'].to_i
      size = psd ? 2400 : 3000 if size <= 0
      size = [[size, MIN_SIZE].max, MAX_SIZE].min
      weight = LINE_WEIGHTS[opts['line'].to_s] || LINE_WEIGHTS['normal']
      touched = (COMMON.keys + ['SilhouetteWidth'] + LAYERS.values.map { |l| l[:ro].keys }.flatten).uniq & ro.keys
      saved = touched.map { |k| [k, ro[k]] }
      saved_shadows = (SHADOW_KEYS & si.keys).map { |k| [k, si[k]] }.to_h
      visibility = model.layers.to_a
      visibility.concat(model.layers.folders) if model.layers.respond_to?(:folders)
      saved_visibility = visibility.map { |item| [item, item.visible?] }.to_h
      active_tag = model.active_layer
      shots = []
      if opts['scope'].to_s != 'current' && model.pages.count > 0
        model.pages.each { |page| shots << [Store.safe_name(page.name), page, Movable.states_of(page)] }
      else
        shots << [I18n.en? ? 'current_view' : '현재화면', nil, nil]
      end
      saved_camera = copy_camera(view.camera) if shots.any? { |_n, p, _s| p && p.use_camera? }
      hidden_pages, original_hidden = hidden_snapshot(model, shots)
      saved_states = shots.any? { |_n, _c, states| states } ? Movable.snapshot : nil
      dir = export_dir
      temporary_changes = saved_states || !original_hidden.empty?
      model.start_operation('컷 내보내기', true) if temporary_changes
      files = []
      tmp = nil
      begin
        tmp = Dir.mktmpdir('contiroom_psd') if psd
        model.active_layer = model.layers[0] if shots.first[1] && active_tag != model.layers[0]
        shots.each_with_index do |(name, page, states), i|
          if page
            view.camera = (page.use_camera? ? page.camera : saved_camera) if saved_camera
            apply_hidden(original_hidden, hidden_pages[page])
            apply_visibility(model, saved_visibility, page)
            shadows = page.use_shadow_info? ? page.shadow_info : saved_shadows
            saved_shadows.each_key { |key| si[key] = shadows[key] unless si[key] == shadows[key] }
          end
          # 일반 장면이나 등록 전 부품에는 직전 컷 대신 내보내기 전 상태를 쓴다.
          Movable.restore(saved_states.merge(states || {})) if saved_states
          width, height = frame_size(aspect_of(view), size)
          base = format('%02d_%s', i + 1, name)
          bitmaps = []
          layers.each do |layer|
            apply_options(ro, COMMON)
            apply_options(ro, LAYERS[layer][:ro])
            apply_options(ro, 'SilhouetteWidth' => weight) if layer == 'profile'
            si['DisplayShadows'] = LAYERS[layer][:shadows]
            file = psd ? "#{base}_#{LAYERS[layer][:ascii]}.bmp" : "#{base}_#{layer_label(layer)}.png"
            path = File.join(psd ? tmp : dir, file)
            raise "이미지를 저장하지 못했습니다: #{file}" unless capture(view, width, height, path)
            psd ? bitmaps << [layer, path] : files << file
          end
          next unless psd
          Psd.write(File.join(dir, "#{base}.psd"),
                    bitmaps.map { |layer, path| [layer_label(layer), LAYERS[layer][:ascii], LAYERS[layer][:blend], path] })
          bitmaps.each { |_l, path| File.delete(path) if File.exist?(path) }
          files << "#{base}.psd"
        end
      ensure
        saved.each do |key, value|
          begin
            ro[key] = value
          rescue StandardError
            nil
          end
        end
        begin
          saved_shadows.each { |key, val| si[key] = val unless si[key] == val }
        ensure
          begin
            apply_visibility(model, saved_visibility)
            model.active_layer = active_tag if model.active_layer != active_tag
          ensure
            begin
              view.camera = saved_camera if saved_camera
              apply_hidden(original_hidden)
              Movable.restore(saved_states) if saved_states
              model.commit_operation if temporary_changes
            rescue StandardError
              model.abort_operation if temporary_changes
              raise
            ensure
              FileUtils.remove_entry(tmp) if tmp && File.directory?(tmp)
            end
          end
        end
      end
      [dir, files]
    end

    # ---------- 작업 전 백업 ----------

    BACKUPS_KEPT = 10

    # 지금 모델 상태를 복사본으로 남긴다. 저장된 적 없는 모델이면 nil.
    def self.backup
      model = Sketchup.active_model
      return nil if model.path.to_s.empty?
      source = model.path.tr('\\', '/')
      name = File.basename(source, '.*')
      dir = File.join(File.dirname(source), "#{name}_백업")
      FileUtils.mkdir_p(dir)
      path = File.join(dir, "#{name}_#{Time.now.strftime('%Y%m%d_%H%M%S_%6N')}.skp")
      raise '모델 사본을 저장하지 못했습니다.' unless model.save_copy(path)
      pattern = /\A#{Regexp.escape(name)}_\d{8}_\d{6}(?:_\d{6})?\.skp\z/
      old = Dir.children(dir).grep(pattern).sort
      old.first([old.length - BACKUPS_KEPT, 0].max).each do |file|
        candidate = File.join(dir, file)
        File.delete(candidate) if candidate != path && File.file?(candidate)
      end
      path
    end

    # ---------- 인물 더미 ----------

    def self.box(parent, x, y, z, w, d, h)
      g = parent.add_group
      face = g.entities.add_face([x, y, z], [x + w, y, z], [x + w, y + d, z], [x, y + d, z])
      face.reverse! if face.normal.z < 0
      face.pushpull(h)
      g
    end

    # 화면 한가운데가 가리키는 곳(바닥 등). 못 찾으면 원점.
    def self.view_center_point
      model = Sketchup.active_model
      cam = model.active_view.camera
      hit = model.raytest([cam.eye, cam.direction])
      hit ? hit[0] : Geom::Point3d.new(0, 0, 0)
    end

    POSES = { 'stand' => '서 있는', 'sit' => '앉은', 'lie' => '누운' }.freeze

    # 원점에 발(앉은 자세는 엉덩이 아래 바닥)이 오도록 상자들을 만든다. 치수는 키 1700mm 기준.
    def self.figure_boxes(pose)
      case pose
      when 'sit' # 의자 높이 450mm 에 앉아 +y 를 본다
        [[-150, 250, 0, 130, 150, 450], [20, 250, 0, 130, 150, 450],       # 종아리
         [-150, -110, 450, 130, 510, 150], [20, -110, 450, 130, 510, 150], # 허벅지
         [-200, -110, 450, 400, 220, 600],                                 # 몸통
         [-300, -55, 500, 90, 110, 550], [210, -55, 500, 90, 110, 550],    # 팔
         [-95, -105, 1090, 190, 210, 260]]                                 # 머리
      else
        [[-150, -75, 0, 130, 150, 800], [20, -75, 0, 130, 150, 800],       # 다리
         [-200, -110, 800, 400, 220, 600],                                 # 몸통
         [-300, -55, 780, 90, 110, 600], [210, -55, 780, 90, 110, 600],    # 팔
         [-95, -105, 1440, 190, 210, 260]]                                 # 머리
      end
    end

    def self.add_figure(position_mm = nil, height_mm = 1700, facing_deg = 0, pose = 'stand')
      model = Sketchup.active_model
      pose = 'stand' unless POSES.key?(pose.to_s)
      height_mm = [[height_mm.to_f <= 0 ? 1700.0 : height_mm.to_f, 500.0].max, 2500.0].min
      s = height_mm / 1700.0
      origin = position_mm ? point_mm(position_mm) : view_center_point
      model.start_operation('인물 더미 추가', true)
      group = model.entities.add_group
      group.name = if I18n.en?
                     "Figure dummy (#{{ 'stand' => 'standing', 'sit' => 'sitting', 'lie' => 'lying' }[pose]}) #{(height_mm / 10).round}cm"
                   else
                     "#{POSES[pose]} 인물 더미 #{(height_mm / 10).round}cm"
                   end
      figure_boxes(pose).each { |dims| box(group.entities, *dims.map { |v| (v * s).mm }) }
      mat = model.materials[FIGURE_MATERIAL] || model.materials.add(FIGURE_MATERIAL)
      mat.color = Sketchup::Color.new(90, 150, 255)
      mat.alpha = 0.6
      group.material = mat
      group.layer = model.layers.add(FIGURE_TAG)
      if pose == 'lie' # 등을 대고 눕힌다: 머리가 +y 쪽, 등이 바닥
        group.transform!(Geom::Transformation.rotation(ORIGIN, X_AXIS, -90.degrees))
        group.transform!(Geom::Transformation.new([0, 0, (110 * s).mm]))
      end
      turn = Geom::Transformation.rotation(ORIGIN, Z_AXIS, facing_deg.to_f.degrees)
      group.transform!(Geom::Transformation.new(origin) * turn)
      model.commit_operation
      group
    rescue StandardError
      model.abort_operation
      raise
    end

    # ---------- 시간대 ----------

    TIMES = {
      'morning' => ['아침', 8, 0], 'noon' => ['한낮', 12, 0], 'afternoon' => ['오후', 15, 0],
      'sunset' => ['해질녘', 17, 15], 'night' => ['밤', nil, nil], 'off' => ['그림자 끄기', nil, nil]
    }.freeze

    def self.set_time(preset)
      raise "알 수 없는 시간대: #{preset}" unless TIMES.key?(preset)
      si = Sketchup.active_model.shadow_info
      label, hour, minute = TIMES[preset]
      if hour
        si['ShadowTime'] = Time.utc(2024, 3, 21, hour, minute)
        si['Light'] = 80
        si['Dark'] = preset == 'sunset' ? 35 : 45
        si['DisplayShadows'] = true
      elsif preset == 'night'
        si['DisplayShadows'] = false
        si['Light'] = 0
        si['Dark'] = 30
      else
        si['DisplayShadows'] = false
        si['Light'] = 80
        si['Dark'] = 45
      end
      label
    end

    # ---------- 소품 보관함 ----------

    def self.prop_names
      Dir.glob(File.join(Store.props_dir, '*.skp')).map { |p| Store.utf8(File.basename(p, '.skp')) }.sort
    end

    def self.save_prop(entity, name)
      model = Sketchup.active_model
      name = Store.safe_name(name)
      raise '소품 이름이 비어 있습니다.' if name.empty?
      unless entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
        raise '그룹이나 컴포넌트만 소품으로 보관할 수 있습니다.'
      end
      model.start_operation("소품 보관: #{name}", true)
      entity = entity.to_component if entity.is_a?(Sketchup::Group)
      entity.definition.name = name
      model.commit_operation
      path = File.join(Store.props_dir, "#{name}.skp")
      raise '소품 파일을 저장하지 못했습니다.' unless entity.definition.save_as(path)
      name
    end

    def self.place_prop(name, position_mm, rotation_deg)
      model = Sketchup.active_model
      path = File.join(Store.props_dir, "#{Store.safe_name(name)}.skp")
      raise "보관함에 '#{name}' 소품이 없습니다. 있는 소품: #{prop_names.join(', ')}" unless File.file?(path)
      origin = position_mm ? point_mm(position_mm) : view_center_point
      model.start_operation("소품 배치: #{name}", true)
      definition = model.definitions.load(path)
      turn = Geom::Transformation.rotation(ORIGIN, Z_AXIS, rotation_deg.to_f.degrees)
      inst = model.entities.add_instance(definition, Geom::Transformation.new(origin) * turn)
      inst.name = name
      model.commit_operation
      inst
    rescue StandardError
      model.abort_operation
      raise
    end

    # ---------- 마무리 점검: 뒤집힌 면 / 겹친 면 ----------

    MAX_SOLID_FACES = 300
    MAX_CHECK_FACES = 6000

    # 면 안쪽의 한 점(가장자리를 피하려고 삼각형의 치우친 지점을 쓴다).
    def self.inner_point(face)
      a, b, c = face.mesh(0).polygon_points_at(1)
      Geom::Point3d.new(a.x * 0.5 + b.x * 0.3 + c.x * 0.2, a.y * 0.5 + b.y * 0.3 + c.y * 0.2,
                        a.z * 0.5 + b.z * 0.3 + c.z * 0.2)
    end

    # 닫힌 덩어리 하나에서 안쪽을 보는 면을 뒤집는다. 면에서 바깥(법선) 쪽으로 쏜 선이
    # 같은 덩어리의 다른 면을 홀수 번 지나면 그 면은 안쪽을 보고 있는 것이다.
    def self.fix_reversed_in(entities)
      faces = entities.grep(Sketchup::Face)
      return 0 if faces.empty? || faces.length > MAX_SOLID_FACES
      return 0 unless entities.grep(Sketchup::Edge).all? { |e| e.faces.length == 2 }
      inward = faces.select do |face|
        start = inner_point(face)
        normal = face.normal
        hits = 0
        faces.each do |other|
          next if other == face || other.normal.perpendicular?(normal)
          pt = Geom.intersect_line_plane([start, normal], other.plane)
          next unless pt
          offset = pt - start
          next unless offset.length > 0.001 && offset.samedirection?(normal)
          hits += 1 if other.classify_point(pt) == Sketchup::Face::PointInside
        end
        hits.odd?
      end
      inward.each(&:reverse!)
      inward.length
    end

    def self.fix_reversed_faces
      model = Sketchup.active_model
      count = 0
      model.start_operation('뒤집힌 면 바로잡기', true)
      count += fix_reversed_in(model.entities)
      model.definitions.each do |d|
        next if d.image? || d.instances.empty?
        count += fix_reversed_in(d.entities)
      end
      model.commit_operation
      count
    rescue StandardError
      model.abort_operation
      raise
    end

    def self.label(ent)
      name = ent.name.to_s
      name = ent.definition.name.to_s if name.empty? && ent.respond_to?(:definition)
      "#{name.empty? ? '이름 없음' : name} (id #{ent.entityID})"
    end

    # 물체(top) 안의 모든 면을 [평면 키, 월드 좌표 경계 상자] 로 모은다.
    def self.collect_faces(entities, transform, top, out)
      entities.each do |ent|
        return if out.length >= MAX_CHECK_FACES
        if ent.is_a?(Sketchup::Face)
          pts = ent.outer_loop.vertices.map { |v| v.position.transform(transform) }
          plane = Geom.fit_plane_to_points(pts)
          sign = plane.first(3).find { |v| v.abs > 1e-6 }.to_f < 0 ? -1 : 1
          key = plane.first(3).map { |v| (v * sign).round(3) } + [(plane[3] * sign / 0.02).round]
          box = Geom::BoundingBox.new
          box.add(pts)
          out << [key, box, top]
        elsif ent.is_a?(Sketchup::Group) || ent.is_a?(Sketchup::ComponentInstance)
          next if ent.hidden?
          collect_faces(ent.definition.entities, transform * ent.transformation, top, out)
        end
      end
    end

    # 서로 다른 물체의 면이 같은 평면에서 겹치는 곳(선이 끊겨 보이는 원인)을 찾는다.
    def self.coplanar_overlaps
      model = Sketchup.active_model
      faces = []
      model.entities.each do |ent|
        next unless ent.is_a?(Sketchup::Group) || ent.is_a?(Sketchup::ComponentInstance)
        next if ent.hidden?
        collect_faces(ent.definition.entities, ent.transformation, ent, faces)
      end
      pairs = {}
      faces.group_by(&:first).each_value do |bucket|
        bucket = bucket.first(200)
        bucket.each_with_index do |(_k, box, top), i|
          bucket[(i + 1)..-1].each do |_k2, box2, top2|
            next if top == top2
            common = box.intersect(box2)
            next if common.empty?
            wide = [common.width, common.height, common.depth].count { |v| v.to_f > 5.mm }
            next if wide < 2
            ids = [top, top2].sort_by(&:entityID)
            pairs[ids.map(&:entityID)] ||= ids.map { |e| label(e) }
          end
        end
      end
      { pairs: pairs.values.first(25), truncated: faces.length >= MAX_CHECK_FACES }
    end

    def self.check_model
      flipped = fix_reversed_faces
      found = coplanar_overlaps
      lines = []
      lines << (flipped > 0 ? "뒤집힌 면 #{flipped}개를 자동으로 바로잡았습니다." : '닫힌 덩어리에서 뒤집힌 면은 찾지 못했습니다.')
      if found[:pairs].empty?
        lines << '서로 다른 물체의 면이 같은 평면에서 겹치는 곳은 찾지 못했습니다.'
      else
        lines << "같은 평면에서 면이 겹치는 것으로 보이는 물체 쌍 #{found[:pairs].length}개 (선이 끊겨 보이는 원인):"
        found[:pairs].each { |a, b| lines << "- #{a} / #{b}" }
        lines << '각 쌍에서 붙는 쪽 물체를 5mm 이상 파묻거나, 겹치는 부분을 잘라 내거나, 중복된 물체면 하나를 지우세요. 고친 뒤 check_model 을 다시 불러 확인하세요.'
      end
      lines << '(면이 너무 많아 일부만 검사했습니다.)' if found[:truncated]
      lines << '열린 면(벽 한 장 등)의 방향은 자동으로 판단하지 못합니다. screenshot 에서 푸르스름한 면이 보이면 직접 reverse! 하세요.'
      lines.join("\n")
    end

    # ---------- 모델 정리 ----------

    def self.counts(model)
      { components: model.definitions.length, materials: model.materials.length, tags: model.layers.length }
    end

    def self.cleanup
      model = Sketchup.active_model
      before = counts(model)
      model.start_operation('안 쓰는 요소 정리', true)
      model.definitions.purge_unused
      model.materials.purge_unused
      model.layers.purge_unused
      model.styles.purge_unused
      model.commit_operation
      heavy = model.definitions.to_a.map do |d|
        faces = d.entities.grep(Sketchup::Face).length
        { name: d.name, faces_each: faces, instances: d.count_instances, faces_total: faces * d.count_instances }
      end
      heavy = heavy.sort_by { |h| -h[:faces_total] }.first(8)
      { before: before, after: counts(model), heaviest_components: heavy }
    end
  end
end

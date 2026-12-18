require 'sketchup.rb'
require 'json'
require 'tmpdir'
require 'fileutils'
require 'securerandom'
module ContiRoom
  DIR = __dir__.dup.force_encoding('UTF-8') unless defined?(DIR)

  # JSON 으로 바꾸기 전에 깨진 글자(잘린 한글, 다른 인코딩의 바이트)를 걸러 낸다.
  # 깨진 글자가 하나라도 있으면 JSON.generate 가 'source sequence is illegal/malformed utf-8' 로 멈춘다.
  def self.clean(obj)
    case obj
    when String
      str = obj.encoding == Encoding::UTF_8 ? obj : obj.dup.force_encoding('UTF-8')
      str.valid_encoding? ? str : str.scrub('?')
    when Array then obj.map { |v| clean(v) }
    when Hash then obj.each_with_object({}) { |(k, v), h| h[clean(k)] = clean(v) }
    else obj
    end
  end
end
require File.join(ContiRoom::DIR, 'i18n')
require File.join(ContiRoom::DIR, 'mcp_server')
require File.join(ContiRoom::DIR, 'movable')
require File.join(ContiRoom::DIR, 'studio')
require File.join(ContiRoom::DIR, 'tools')
require File.join(ContiRoom::DIR, 'agent')

module ContiRoom
  PREF = 'ContiRoom'.freeze
  OLD_PREF = 'ChatModeler'.freeze # 이름을 바꾸기 전(0.4 이하)의 설정
  MAX_IMAGE_BYTES = 10 * 1024 * 1024
  REFINE_ROUNDS = 2
  REVIEW_PROMPT = "[자동 검수] 방금 만든 결과를 서로 다른 방향에서 screenshot 으로 2장 이상 확인하고, " \
                  "뚫린 면, 떠 있는 물체, 겹침, 어색한 비례, 빠진 재질, 허전한 곳을 찾아 고치세요. " \
                  "고친 뒤에는 check_model 도 부르세요. 사용자에게 질문하지 말고 스스로 판단하세요. 더 고칠 것이 없으면 아무것도 바꾸지 말고 " \
                  "'검수 완료'라고만 답하세요.".freeze
  FINISH_PROMPT = "[마무리 점검] check_model 을 부르고, 겹친 면이 보고되면 고친 뒤 다시 check_model 로 확인하세요. " \
                  "screenshot 으로 푸르스름하게 뒤집힌 면이나 끊긴 선이 남았는지도 한 번 보세요. " \
                  "사용자에게 질문하지 말고, suggest_next 도 다시 부르지 마세요. " \
                  "끝나면 고친 것만 한 줄로 알려 주고, 고칠 것이 없었으면 '점검 완료'라고만 답하세요.".freeze
  MODELING_TOOLS = %w[execute_ruby place_prop].freeze
  BACKUP_EVERY = 600 # 초
  LOG_KEPT = 300
  DETAILS = { 'simple' => '간단하게 (큰 형태 위주)', 'normal' => '보통', 'fine' => '세밀하게 (소품과 몰딩까지)' }.freeze
  NOISE = /codex_skills_extension|failed to load skill|Reading prompt from stdin/.freeze

  class << self
    def workdir
      @workdir ||= File.join(Dir.tmpdir, 'contiroom')
    end

    def show
      if @dialog && @dialog.visible?
        @dialog.bring_to_front
        return
      end
      @dialog = UI::HtmlDialog.new(
        dialog_title: '콘티룸', preferences_key: 'ContiRoom.Dialog',
        width: 420, height: 720, min_width: 320, min_height: 400,
        resizable: true, style: UI::HtmlDialog::STYLE_DIALOG
      )
      @dialog.set_file(File.join(ContiRoom::DIR, 'ui', 'chat.html'))
      @dialog.add_action_callback('ready') { |_ctx| on_ready }
      @dialog.add_action_callback('send') { |_ctx, json| guard { on_send(JSON.parse(json.to_s)) } }
      @dialog.add_action_callback('stop') do |_ctx|
        @stopped = true
        @agent.stop if @agent
      end
      @dialog.add_action_callback('export_cuts') { |_ctx, fmt| guard { on_export_cuts(fmt.to_s) } }
      @dialog.add_action_callback('add_dummy') { |_ctx, pose| guard { on_add_dummy(pose.to_s) } }
      @dialog.add_action_callback('time_of_day') { |_ctx, preset| guard { on_time_of_day(preset.to_s) } }
      @dialog.add_action_callback('save_prop') { |_ctx| guard { on_save_prop } }
      @dialog.add_action_callback('select_project') { |_ctx, name| guard { on_select_project(name.to_s) } }
      @dialog.add_action_callback('new_project') { |_ctx| guard { on_new_project } }
      @dialog.add_action_callback('new_chat') do |_ctx|
        unless busy?
          load_model_chat
          @session_id = nil
          @restored = false
          @log = []
          Store.delete_chat(@model_path)
        end
      end
      @dialog.add_action_callback('toggle_tool') { |_ctx| guard { on_toggle_tool } }
      @dialog.add_action_callback('set_aspect') { |_ctx, ratio| guard { on_set_aspect(ratio.to_s) } }
      @dialog.add_action_callback('pick_image') { |_ctx| guard { on_pick_image } }
      @dialog.add_action_callback('paste_image') { |_ctx, data_url| guard { on_paste_image(data_url.to_s) } }
      @dialog.add_action_callback('set_theme') do |_ctx, mode|
        guard { Sketchup.write_default(PREF, 'theme', mode.to_s) if THEMES.include?(mode.to_s) }
      end
      @dialog.add_action_callback('set_lang') do |_ctx, lang|
        guard do
          if I18n::LANGS.include?(lang.to_s)
            Sketchup.write_default(PREF, 'lang', lang.to_s)
            on_ready
          end
        end
      end
      @dialog.add_action_callback('save_settings') { |_ctx, json| guard { on_save_settings(JSON.parse(json.to_s)) } }
      @dialog.set_on_closed { shutdown }
      startup
      @dialog.show
    end

    private

    # 새 이름으로 저장된 값이 없으면 예전 이름으로 저장된 값을 읽는다.
    def pref(key, default = '')
      value = Sketchup.read_default(PREF, key, nil)
      value = Sketchup.read_default(OLD_PREF, key, nil) if value.nil?
      value.nil? ? default : value
    end

    def busy?
      @agent && @agent.running?
    end

    def guard
      yield
    rescue StandardError => e
      emit(kind: 'error', text: "#{e.class}: #{e.message}")
    end

    LOGGED = { 'text' => 'ai', 'tool' => 'tool', 'note' => 'note', 'error' => 'err' }.freeze

    # AI 가 쓴 글(text)과 대화 기록(history)은 그대로 두고, 확장이 만드는 안내 문구만 지금 언어로 바꾼다.
    TRANSLATED = %w[tool note error reset attached].freeze

    def emit(event)
      if I18n.en? && TRANSLATED.include?(event[:kind].to_s)
        event = event.dup
        %i[text label note name].each { |key| event[key] = I18n.tr(event[key]) if event[key].is_a?(String) }
      end
      kind = LOGGED[event[:kind].to_s]
      record(kind, event[:text] || event[:label]) if kind
      return unless @dialog && @dialog.visible?
      @dialog.execute_script("CM.onEvent(#{JSON.generate(ContiRoom.clean(event))})")
    end

    # ---------- 모델 파일별 대화 기록 ----------

    def record(kind, text)
      @log ||= []
      @log << { 'k' => kind, 't' => ContiRoom.clean(text.to_s) }
      @log.shift while @log.length > LOG_KEPT
    end

    def persist
      Store.save_chat(@model_path, 'backend' => backend, 'project' => project,
                                   'session_id' => @session_id, 'log' => @log || [])
    end

    # 지금 열린 모델의 지난 대화를 불러온다. 다른 모델로 바뀌었으면 true.
    def load_model_chat
      model = Sketchup.active_model
      path = model.path.to_s
      if @chat_loaded && @chat_model == model
        return false if path == @model_path
        # 첫 저장이나 다른 이름으로 저장한 경우 현재 대화를 유지한다.
        @model_path = path
        @last_backup = nil
        persist unless @log.empty? && !@session_id
        return false
      end
      if @chat_loaded && @server
        @server.close
        @server = McpServer.new(Tools)
      end
      @chat_model = model
      @chat_loaded = true
      @model_path = path
      @session_id = nil
      @log = []
      @restored = false
      @last_backup = nil
      data = Store.load_chat(path)
      if data
        @log = (data['log'].is_a?(Array) ? data['log'] : []).select { |e| e.is_a?(Hash) }
        if data['backend'] == backend && data['project'].to_s == project && !data['session_id'].to_s.empty?
          @session_id = data['session_id']
          @restored = true
        end
      end
      true
    end

    def startup
      Tools.on_suggest = lambda { |options| @suggestions = options }
      Tools.project_settings = lambda { Store.projects[project] }
      bind_project
      @server ||= McpServer.new(Tools)
      @agent ||= Agent.new(workdir)
      @timer ||= UI.start_timer(0.1, true) { tick }
    end

    def shutdown
      @agent.stop if @agent
      UI.stop_timer(@timer) if @timer
      @timer = nil
      @server.close if @server
      @server = nil
      @agent = nil
      @session_id = nil
      @chat_loaded = false
      @chat_model = nil
    end

    def tick
      return if @ticking
      @ticking = true
      begin
        # 다른 모델로 넘어간 뒤 이전 작업의 도구 호출이 새 모델에 적용되지 않게 한다.
        if @chat_loaded && Sketchup.active_model && @chat_model != Sketchup.active_model
          if busy?
            unless @stopped
              @stopped = true
              @agent.stop
            end
            @agent.poll.each { |ev| on_agent_event(ev) }
            return
          end
          on_ready
        elsif @chat_loaded && Sketchup.active_model && @chat_model.path.to_s != @model_path
          load_model_chat
        end
        @server.poll if @server && !@stopped && @chat_loaded && Sketchup.active_model
        @agent.poll.each { |ev| on_agent_event(ev) } if @agent
      rescue StandardError => e
        emit(kind: 'error', text: "#{e.class}: #{e.message}")
      ensure
        @ticking = false
      end
    end

    # 설정은 AI 종류(claude / codex)마다 따로 저장한다.
    def backend
      b = pref('backend', 'claude').to_s
      Agent::BACKENDS.include?(b) ? b : 'claude'
    end

    def setting(key, which = backend)
      pref("#{which}_#{key}", '').to_s
    end

    def project
      name = pref('project', '').to_s
      Store.projects.key?(name) ? name : ''
    end

    THEMES = %w[light dark system].freeze
    EXPORT_KINDS = { '전부 (선 2종 + 색 3종)' => nil, '선만 (은선, 프로필)' => %w[lines],
                     '색만 (색, 텍스쳐, 그림자)' => %w[colors] }.freeze

    def theme
      value = pref('theme', 'light').to_s
      THEMES.include?(value) ? value : 'light'
    end

    def refine?
      pref('refine', false) ? true : false
    end

    # AI 가 save_project_style 을 부르면 지금 프로젝트에 저장한다.
    def bind_project
      name = project
      Tools.on_save_style = if name.empty?
                              nil
                            else
                              lambda do |style|
                                Store.save_project(name, 'style' => style)
                                on_ready
                                "'#{name}' 프로젝트의 스타일 시트를 저장했습니다."
                              end
                            end
    end

    def on_ready
      changed = load_model_chat
      settings = {}
      Agent::BACKENDS.each { |b| settings[b] = { cli: setting('cli', b), model: setting('model', b) } }
      projects = Store.projects
      emit(kind: 'init', backend: backend, cli: Agent.find_cli(backend, setting('cli')),
           settings: settings, busy: busy? ? true : false, refine: refine?, theme: theme, lang: I18n.lang,
           projects: projects.keys, project: project, fields: projects[project] || {})
      emit(kind: 'history', log: @log, resumed: @session_id ? true : false) if changed
    end

    def on_save_settings(data)
      which = data['backend'].to_s
      raise '알 수 없는 AI 종류입니다.' unless Agent::BACKENDS.include?(which)
      raise 'AI 가 작업 중일 때는 설정을 바꿀 수 없습니다.' if busy?
      # 다른 AI 로 바꾸면 이전 대화는 이어갈 수 없다.
      if which != backend
        @session_id = nil
        @restored = false
      end
      Sketchup.write_default(PREF, 'backend', which)
      Sketchup.write_default(PREF, "#{which}_cli", data['cli'].to_s.strip)
      Sketchup.write_default(PREF, "#{which}_model", data['model'].to_s.strip)
      Sketchup.write_default(PREF, 'refine', data['refine'] ? true : false)
      name = project
      fields = data['fields']
      if !name.empty? && fields.is_a?(Hash)
        before = Store.projects[name]
        Store.save_project(name, fields)
        @style_changed = true if Store.projects[name] != before
      end
      on_ready
    end

    def on_select_project(name)
      raise 'AI 가 작업 중일 때는 프로젝트를 바꿀 수 없습니다.' if busy?
      name = '' unless Store.projects.key?(name)
      load_model_chat
      Sketchup.write_default(PREF, 'project', name)
      @session_id = nil
      @restored = false
      @log = []
      Store.delete_chat(@model_path)
      bind_project
      on_ready
      emit(kind: 'reset', note: name.empty? ? '프로젝트 없이 작업합니다.' : "'#{name}' 프로젝트로 바꿨습니다. 새 대화로 시작합니다.")
    end

    def on_new_project
      raise 'AI 가 작업 중일 때는 프로젝트를 만들 수 없습니다.' if busy?
      input = UI.inputbox(['프로젝트(작품) 이름', '나라 / 지역', '시대', '장르 / 분위기'].map { |s| I18n.label(s) },
                          ['', I18n.label('한국'), I18n.label('현대'), ''], I18n.label('새 프로젝트'))
      return unless input
      name = Store.safe_name(input[0])
      raise '프로젝트 이름이 비어 있습니다.' if name.empty?
      raise "'#{name}' 프로젝트가 이미 있습니다." if Store.projects.key?(name)
      Store.save_project(name, 'country' => input[1].to_s.strip, 'era' => input[2].to_s.strip,
                               'mood' => input[3].to_s.strip, 'detail' => 'normal')
      on_select_project(name)
    end

    def style_block
      name = project
      return "[프로젝트 설정]\n선택된 프로젝트가 없습니다. 스타일 기록은 건너뛰세요.\n\n" if name.empty?
      f = Store.projects[name]
      lines = ["[프로젝트 설정: #{name}]"]
      lines << "- 나라 / 지역: #{f['country']}" unless f['country'].strip.empty?
      lines << "- 시대: #{f['era']}" unless f['era'].strip.empty?
      lines << "- 장르 / 분위기: #{f['mood']}" unless f['mood'].strip.empty?
      lines << "- 디테일 수준: #{DETAILS[f['detail']]}" if DETAILS.key?(f['detail'])
      lines << "- 기본 컷 비율: #{f['ratio']}" unless f['ratio'].strip.empty?
      style = f['style'].strip
      style = '(아직 비어 있음. 첫 배경을 만들며 정한 것을 save_project_style 로 기록하세요.)' if style.empty?
      lines << "- 스타일 시트:\n#{style}"
      lines.join("\n") + "\n\n"
    end

    # 영어 화면일 때 AI 에게 주는 언어 지시
    LANG_NOTE = "[Language] The user's interface language is English. Write every reply to the user in English, " \
                "and write suggest_next options, cut (scene) names, part names, prop names and tag names in English. " \
                "When you are told to answer exactly '검수 완료' or '점검 완료', answer 'Review complete' or 'Check complete' instead.\n\n".freeze

    def intro
      text = "[작업 안내]\n#{Tools::GUIDE}\n#{style_block}"
      props = Studio.prop_names
      text << "[소품 보관함]\n#{props.first(80).join(', ')}\n\n" unless props.empty?
      text << LANG_NOTE if I18n.en?
      text << "[사용자 요청]\n"
    end

    def run_agent(prompt, images = [], keep_suggestions = false)
      cli = Agent.find_cli(backend, setting('cli'))
      raise "#{backend} 명령을 찾지 못했습니다. 설치하고 터미널에서 한 번 로그인한 뒤, 설정에 실행 파일 경로를 적어 주세요." unless cli
      @got_result = false
      @turn_error = false
      @tool_started = false
      @turn_errors = []
      @turn_modeled = false
      @turn_checked = false
      @said_before_suggest = false
      @last_text = ''
      @suggestions = nil unless keep_suggestions
      @agent.start(prompt, backend: backend, cli: cli, mcp_url: @server.url, token: @server.token,
                           model: setting('model'), session_id: @session_id, images: images)
    end

    def on_send(data)
      text = data['text'].to_s.strip
      images = (data['images'] || []).map(&:to_s).select do |p|
        File.file?(p) && File.dirname(File.expand_path(p)) == File.expand_path(attach_dir)
      end
      return if text.empty? && images.empty?
      raise 'AI 가 아직 작업 중입니다.' if busy?
      if load_model_chat
        emit(kind: 'history', log: @log, resumed: @session_id ? true : false)
        emit(kind: 'note', text: '다른 모델 파일이 열려 있어서 그 파일의 대화로 바꿨습니다.')
      end
      record('user', text + (images.empty? ? '' : "\n[이미지 #{images.length}장]"))
      backup_now
      @user_images = images
      prompt = ''
      if @session_id.nil?
        prompt << intro
      elsif @style_changed
        prompt << "[프로젝트 설정이 수정되었습니다. 이제부터 이것을 따르세요.]\n#{style_block}"
      end
      @style_changed = false
      # 대화 도중에 언어를 바꿔도 따라오도록 매번 짧게 알려 준다.
      prompt << "(Reply in English.)\n" if I18n.en? && !@session_id.nil?
      @user_text = text.dup
      if !images.empty? && backend == 'codex'
        @user_text << "\n\n(참고 이미지 #{images.length}장을 첨부했습니다.)"
      elsif !images.empty?
        @user_text << "\n\n첨부한 참고 이미지 (Read 도구로 열어서 확인):\n"
        images.each { |p| @user_text << "- #{p}\n" }
      end
      @stopped = false
      @finishing = false
      @refine_left = refine? ? REFINE_ROUNDS : 0
      run_agent(prompt + @user_text, images)
      emit(kind: 'started')
    end

    def tool_label(ev)
      case ev['name']
      when 'execute_ruby'
        name = ev['input']['operation_name'].to_s
        name.empty? ? '모델링 중' : name
      when 'get_model_info' then '모델 살펴보는 중'
      when 'screenshot' then '화면 확인 중'
      when 'undo' then '실행 취소'
      when 'save_cut' then "컷 저장: #{ev['input']['name']}"
      when 'export_cuts' then '컷 이미지 내보내는 중'
      when 'add_scale_figure' then '인물 더미 세우는 중'
      when 'set_time_of_day' then '시간대 바꾸는 중'
      when 'save_prop' then "소품 보관: #{ev['input']['name']}"
      when 'place_prop' then "소품 배치: #{ev['input']['name']}"
      when 'cleanup_model' then '안 쓰는 요소 정리 중'
      when 'check_model' then '마무리 점검 중 (뒤집힌 면, 겹친 면)'
      when 'make_movable' then "움직이는 부품 등록: #{ev['input']['name']}"
      when 'set_state' then '부품 움직이는 중'
      when 'set_clock' then "시계 맞추는 중: #{ev['input']['time']}"
      when 'save_project_style' then '프로젝트 스타일 기록 중'
      when 'Read' then '참고 이미지 보는 중'
      end
    end

    def on_agent_event(ev)
      case ev['type']
      when 'session' then @session_id = ev['id']
      when 'text'
        return if ev['text'].strip.empty?
        # 제안 버튼을 띄운 뒤에 같은 말을 한 번 더 하는 경우가 많아서, 그 뒤의 글은 버린다.
        return if @said_before_suggest
        @last_text = ev['text']
        emit(kind: 'text', text: ev['text'])
      when 'tool'
        @tool_started = true
        @turn_modeled = true if MODELING_TOOLS.include?(ev['name'])
        @turn_checked = true if ev['name'] == 'check_model'
        @said_before_suggest = true if ev['name'] == 'suggest_next' && !@last_text.empty?
        label = tool_label(ev)
        emit(kind: 'tool', label: label) if label
      when 'error'
        @turn_error = true
        @turn_errors << ev['text'] unless ev['text'].empty?
      when 'result' then @got_result = true
      when '_exit' then on_turn_end(ev)
      end
    end

    def on_turn_end(ev)
      # 연결 오류나 도구 실행 후 중단된 요청을 다시 보내면 같은 물체가 두 번 생길 수 있다.
      errors = @turn_errors.dup
      details = (errors + [ev['stderr']]).join("\n")
      missing = /(?:session|thread|conversation|rollout).{0,100}(?:not found|does not exist|expired)|(?:no|cannot find|could not find|failed to find|unknown|invalid) (?:stored )?(?:session|thread|conversation|rollout)/i
      if @restored && !@stopped && !@tool_started && (@turn_error || !@got_result) &&
         @last_text.empty? && details.match?(missing)
        # 저장해 둔 지난 대화를 AI 쪽에서 더는 이어갈 수 없는 경우: 새 대화로 다시 보낸다.
        @restored = false
        @session_id = nil
        begin
          run_agent(intro + @user_text.to_s, @user_images || [])
          emit(kind: 'note', text: '지난 대화를 이어갈 수 없어서 새 대화로 다시 시작합니다.')
          return
        rescue StandardError => e
          @turn_error = true
          emit(kind: 'error', text: e.message)
        end
      end
      if @stopped && @server
        @server.close
        @server = McpServer.new(Tools)
      end
      errors.uniq.each { |message| emit(kind: 'error', text: message) } unless @stopped
      if !@got_result && !@stopped && errors.empty?
        @turn_error = true
        msg = ev['stderr'].to_s.split("\n").reject { |l| l =~ NOISE }.join("\n").strip
        msg = 'AI 프로세스가 응답 없이 끝났습니다.' if msg.empty?
        emit(kind: 'error', text: msg)
      end
      # AI 가 모델을 고쳐 놓고 마무리 점검을 건너뛰었으면 한 번 시킨다.
      if !@turn_error && !@stopped && @turn_modeled && !@turn_checked && !@finishing
        begin
          run_agent(FINISH_PROMPT, [], true)
          @finishing = true
          emit(kind: 'tool', label: '마무리 점검을 시키는 중')
          return
        rescue StandardError => e
          emit(kind: 'error', text: e.message)
        end
      end
      @turn_modeled ||= @finishing
      @finishing = false
      review = !@turn_error && !@stopped && @turn_modeled && @refine_left.to_i > 0 &&
               !@last_text.include?('검수 완료') && @last_text !~ /review complete/i
      if review
        round = REFINE_ROUNDS - @refine_left + 1
        @refine_left -= 1
        begin
          run_agent(REVIEW_PROMPT, [], true)
          emit(kind: 'tool', label: "더블체크: 스스로 검수하는 중 (#{round}/#{REFINE_ROUNDS})")
          return
        rescue StandardError => e
          emit(kind: 'error', text: e.message)
        end
      end
      emit(kind: 'suggest', options: @suggestions) if @suggestions && !@suggestions.empty? && !@stopped
      @restored = false
      persist
      emit(kind: 'done')
    end

    # AI 가 모델을 건드리기 전에 복사본을 남긴다(저장된 파일만, 10분에 한 번).
    def backup_now
      return if @last_backup && Time.now - @last_backup < BACKUP_EVERY
      path = Studio.backup
      return unless path
      @last_backup = Time.now
      emit(kind: 'note', text: "작업 전 백업을 남겼습니다: #{File.basename(path)}")
    rescue StandardError => e
      emit(kind: 'note', text: "백업을 남기지 못했습니다 (#{e.message}). 직접 저장해 두세요.")
    end

    # ---------- AI 없이 바로 실행되는 버튼들 ----------

    def idle!
      raise 'AI 가 작업 중일 때는 쓸 수 없습니다. 끝난 뒤에 눌러 주세요.' if busy?
    end

    def on_export_cuts(format)
      idle!
      psd = format == 'psd'
      kinds = EXPORT_KINDS.keys
      last = pref('export_size', psd ? 2400 : 3000).to_i
      last = psd ? 2400 : 3000 if last <= 0
      last_kind = kinds.include?(pref('export_kind', '').to_s) ? pref('export_kind', '').to_s : kinds.first
      range = "#{Studio::MIN_SIZE}~#{Studio::MAX_SIZE}"
      prompts = [I18n.en? ? "Image size: long side in pixels (#{range})" : "이미지 크기: 긴 변 픽셀 (#{range})"]
      shown = kinds.map { |k| I18n.label(k) }
      defaults = [last.to_s]
      lists = ['']
      unless psd
        prompts << I18n.label('내보낼 종류')
        defaults << I18n.label(last_kind)
        lists << shown.join('|')
      end
      input = UI.inputbox(prompts, defaults, lists, I18n.label(psd ? 'PSD 로 컷 내보내기' : 'PNG 로 컷 내보내기'))
      unless input
        emit(kind: 'note', text: '컷 내보내기를 취소했습니다.')
        return
      end
      raw = input[0].to_s.strip
      match = raw.match(/\A([0-9]+|[0-9]{1,3},[0-9]{3})(?:\s*px)?\z/i)
      size = match ? match[1].delete(',').to_i : 0
      raise "이미지 크기는 #{range} 사이의 숫자로 적어 주세요." unless size.between?(Studio::MIN_SIZE, Studio::MAX_SIZE)
      kind = psd ? kinds.first : (kinds[shown.index(input[1].to_s) || 0])
      Sketchup.write_default(PREF, 'export_size', size)
      Sketchup.write_default(PREF, 'export_kind', kind) unless psd
      dir, files = Studio.export_cuts('format' => format, 'size' => size, 'layers' => EXPORT_KINDS[kind],
                                      'line' => (Store.projects[project] || {})['line'])
      what = psd ? '은선 / 프로필 / 색 / 텍스쳐 / 그림자 레이어가 나뉜 PSD' : "#{kind} PNG"
      emit(kind: 'note', text: "컷 파일 #{files.length}개를 저장했습니다 (#{what}, 긴 변 #{size}px).\n#{dir}")
      UI.openURL("file:///#{dir}")
    end

    def on_add_dummy(pose)
      idle!
      group = Studio.add_figure(nil, 1700, 0, pose)
      emit(kind: 'note', text: "#{group.name} 를 화면 가운데에 놓았습니다. 이동 도구로 옮길 수 있습니다.")
    end

    def on_toggle_tool
      idle!
      count = Movable.all.length
      raise '이 모델에는 아직 움직이는 부품이 없습니다. "문이랑 서랍 열 수 있게 해 줘"라고 말해 보세요.' if count.zero?
      Sketchup.active_model.select_tool(Movable::ToggleTool.new)
      emit(kind: 'note', text: "움직이는 부품 #{count}개가 있습니다. 스케치업 화면에서 문, 서랍, 조명을 클릭하면 열고 닫거나 켜고 끕니다. 다른 도구(선택 도구 등)를 고르면 끝납니다.")
    end

    def on_set_aspect(ratio)
      idle!
      Studio.set_aspect(ratio)
      emit(kind: 'note', text: ratio == 'free' ? '컷 비율: 자유 (창 비율 그대로)' : "컷 비율: #{ratio}. 화면의 회색 띠 안쪽이 컷에 담기는 범위입니다.")
    end

    def on_time_of_day(preset)
      idle!
      emit(kind: 'note', text: "시간대: #{Studio.set_time(preset)}")
    end

    def on_save_prop
      idle!
      ent = Sketchup.active_model.selection.first
      raise '보관할 물체(그룹이나 컴포넌트)를 먼저 선택해 주세요.' unless ent
      default = ent.respond_to?(:name) ? ent.name.to_s : ''
      input = UI.inputbox([I18n.label('소품 이름')], [default], I18n.label('소품 보관함에 저장'))
      return unless input
      emit(kind: 'note', text: "'#{Studio.save_prop(ent, input[0])}' 소품을 보관함에 저장했습니다. 다른 배경에서 \"#{Store.safe_name(input[0])} 놓아 줘\"라고 하면 됩니다.")
    end

    def attach_dir
      dir = File.join(workdir, 'attachments')
      FileUtils.mkdir_p(dir)
      dir
    end

    def on_pick_image
      path = UI.openpanel(I18n.label('참고 이미지 선택'), '', 'Images|*.png;*.jpg;*.jpeg;*.webp;*.gif||')
      return unless path
      ext = File.extname(path).downcase
      raise '이미지 파일(png, jpg, webp, gif)만 첨부할 수 있습니다.' unless %w[.png .jpg .jpeg .webp .gif].include?(ext)
      raise '이미지가 너무 큽니다 (최대 10MB).' if File.size(path) > MAX_IMAGE_BYTES
      dest = File.join(attach_dir, "ref_#{SecureRandom.hex(4)}#{ext}")
      FileUtils.cp(path, dest)
      emit(kind: 'attached', path: dest, name: File.basename(path))
    end

    def on_paste_image(data_url)
      m = data_url.match(%r{\Adata:image/(png|jpeg|webp|gif);base64,(.+)\z}m)
      return unless m
      data = m[2].unpack('m').first
      raise '이미지가 너무 큽니다 (최대 10MB).' if data.bytesize > MAX_IMAGE_BYTES
      ext = m[1] == 'jpeg' ? 'jpg' : m[1]
      dest = File.join(attach_dir, "paste_#{SecureRandom.hex(4)}.#{ext}")
      File.open(dest, 'wb') { |f| f.write(data) }
      emit(kind: 'attached', path: dest, name: '붙여넣은 이미지')
    end
  end

  unless file_loaded?(__FILE__)
    UI.menu('Extensions').add_item('콘티룸 (ContiRoom)') { ContiRoom.show }
    file_loaded(__FILE__)
  end
end

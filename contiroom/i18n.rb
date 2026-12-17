# 화면에 나오는 안내 문구의 영어 번역.
# 코드의 문구는 한국어로 두고, 언어가 영어일 때 화면에 내보내기 직전에 이 표로 바꾼다.
# 표에 없는 문구는 한국어 그대로 나간다.
module ContiRoom
  module I18n
    LANGS = %w[ko en].freeze

    EN = [
      [/\ARuntimeError: /, ''],
      ['알 수 없는 AI 종류입니다.', 'Unknown AI type.'],
      ['AI 가 작업 중일 때는 설정을 바꿀 수 없습니다.', 'Settings cannot be changed while the AI is working.'],
      ['AI 가 작업 중일 때는 프로젝트를 바꿀 수 없습니다.', 'The project cannot be changed while the AI is working.'],
      ['AI 가 작업 중일 때는 프로젝트를 만들 수 없습니다.', 'A project cannot be created while the AI is working.'],
      ['AI 가 작업 중일 때는 쓸 수 없습니다. 끝난 뒤에 눌러 주세요.', 'Not available while the AI is working. Try again when it finishes.'],
      ['AI 가 아직 작업 중입니다.', 'The AI is still working.'],
      ['프로젝트 없이 작업합니다.', 'Working without a project.'],
      [/'(.*)' 프로젝트로 바꿨습니다\. 새 대화로 시작합니다\./, "Switched to project '\\1'. Starting a new chat."],
      ['프로젝트 이름이 비어 있습니다.', 'The project name is empty.'],
      [/'(.*)' 프로젝트가 이미 있습니다\./, "A project named '\\1' already exists."],
      [/(\S+) 명령을 찾지 못했습니다\. 설치하고 터미널에서 한 번 로그인한 뒤, 설정에 실행 파일 경로를 적어 주세요\./,
       "The '\\1' command was not found. Install it, log in once in a terminal, then enter the executable path in Settings."],
      ['다른 모델 파일이 열려 있어서 그 파일의 대화로 바꿨습니다.', 'A different model file is open, so the chat switched to that file.'],
      ['지난 대화를 이어갈 수 없어서 새 대화로 다시 시작합니다.', 'The previous chat could not be resumed, so a new chat was started.'],
      ['AI 프로세스가 응답 없이 끝났습니다.', 'The AI process ended without a reply.'],
      ['마무리 점검을 시키는 중', 'Asking for a finishing check'],
      [/더블체크: 스스로 검수하는 중 \((\d+)\/(\d+)\)/, 'Double check: self-review in progress (\\1/\\2)'],
      [/작업 전 백업을 남겼습니다: (.*)/, 'Backup saved before working: \\1'],
      [/백업을 남기지 못했습니다 \((.*)\)\. 직접 저장해 두세요\./, 'Could not save a backup (\\1). Please save the file yourself.'],
      [/이미지 크기는 (\S+) 사이의 숫자로 적어 주세요\./, 'Enter the image size as a number between \\1.'],
      [/컷 파일 (\d+)개를 저장했습니다 \((.*), 긴 변 (\d+)px\)\./, 'Saved \\1 cut files (\\2, long side \\3 px).'],
      ['은선 / 프로필 / 색 / 텍스쳐 / 그림자 레이어가 나뉜 PSD', 'layered PSD: hidden line / profile / color / texture / shadow'],
      [/(.*) 를 화면 가운데에 놓았습니다\. 이동 도구로 옮길 수 있습니다\./, 'Placed \\1 at the center of the view. Use the Move tool to reposition it.'],
      [/이 모델에는 아직 움직이는 부품이 없습니다\..*/, 'This model has no movable parts yet. Try saying "make the doors and drawers openable".'],
      [/움직이는 부품 (\d+)개가 있습니다\..*/m,
       'There are \\1 movable parts. Click a door, drawer, light or curtain in the SketchUp view to open, close or switch it. Pick another tool (for example Select) to finish.'],
      ['컷 비율: 자유 (창 비율 그대로)', 'Cut ratio: free (same as the window)'],
      [/컷 비율: (\S+)\. 화면의 회색 띠 안쪽이 컷에 담기는 범위입니다\./, 'Cut ratio: \\1. The area inside the gray bars is what the cut captures.'],
      [/시간대: 아침/, 'Time of day: morning'], [/시간대: 한낮/, 'Time of day: noon'], [/시간대: 오후/, 'Time of day: afternoon'],
      [/시간대: 해질녘/, 'Time of day: sunset'], [/시간대: 밤/, 'Time of day: night'], [/시간대: 그림자 끄기/, 'Shadows off'],
      ['보관할 물체(그룹이나 컴포넌트)를 먼저 선택해 주세요.', 'Select the object (group or component) to save first.'],
      [/'(.*)' 소품을 보관함에 저장했습니다\. 다른 배경에서 "(.*) 놓아 줘"라고 하면 됩니다\./,
       "Saved '\\1' to the prop library. In another scene, say \"place the \\2\"."],
      ['컷 내보내기를 취소했습니다.', 'Cut export cancelled.'],
      ['이미지 파일(png, jpg, webp, gif)만 첨부할 수 있습니다.', 'Only image files (png, jpg, webp, gif) can be attached.'],
      ['이미지가 너무 큽니다 (최대 10MB).', 'The image is too large (10 MB max).'],
      ['붙여넣은 이미지', 'pasted image'],
      # AI 가 지금 하는 일 표시
      ['모델링 중', 'Modeling'], ['모델 살펴보는 중', 'Inspecting the model'], ['화면 확인 중', 'Checking the view'],
      ['실행 취소', 'Undo'], [/컷 저장: /, 'Saving cut: '], ['컷 이미지 내보내는 중', 'Exporting cut images'],
      ['인물 더미 세우는 중', 'Placing a figure dummy'], ['시간대 바꾸는 중', 'Changing the time of day'],
      [/소품 보관: /, 'Saving prop: '], [/소품 배치: /, 'Placing prop: '], ['안 쓰는 요소 정리 중', 'Cleaning up unused items'],
      ['마무리 점검 중 (뒤집힌 면, 겹친 면)', 'Finishing check (reversed and overlapping faces)'],
      [/움직이는 부품 등록: /, 'Registering movable part: '], ['부품 움직이는 중', 'Moving a part'],
      [/시계 맞추는 중: /, 'Setting the clock: '], ['프로젝트 스타일 기록 중', 'Recording the project style'],
      ['참고 이미지 보는 중', 'Looking at the reference image'],
      [/\[이미지 (\d+)장\]/, '[\\1 image(s)]'],
      ['전부 (선 2종 + 색 3종)', 'All (2 line + 3 color layers)'], ['선만 (은선, 프로필)', 'Lines only (hidden line, profile)'],
      ['색만 (색, 텍스쳐, 그림자)', 'Colors only (color, texture, shadow)']
    ].freeze

    # 입력 창(inputbox)과 파일 창에 쓰는 문구
    LABELS = {
      '프로젝트(작품) 이름' => 'Project (series) name', '나라 / 지역' => 'Country / region', '시대' => 'Era',
      '장르 / 분위기' => 'Genre / mood', '새 프로젝트' => 'New project', '한국' => 'Korea', '현대' => 'Present day',
      '내보낼 종류' => 'Layers to export', 'PSD 로 컷 내보내기' => 'Export cuts as PSD', 'PNG 로 컷 내보내기' => 'Export cuts as PNG',
      '소품 이름' => 'Prop name', '소품 보관함에 저장' => 'Save to prop library', '참고 이미지 선택' => 'Choose a reference image',
      '전부 (선 2종 + 색 3종)' => 'All (2 line + 3 color layers)', '선만 (은선, 프로필)' => 'Lines only (hidden line, profile)',
      '색만 (색, 텍스쳐, 그림자)' => 'Colors only (color, texture, shadow)'
    }.freeze

    def self.lang
      value = Sketchup.read_default('ContiRoom', 'lang', 'ko').to_s
      LANGS.include?(value) ? value : 'ko'
    end

    def self.en?
      lang == 'en'
    end

    # 화면에 내보낼 문구를 지금 언어로
    def self.tr(text)
      return text unless en? && text.is_a?(String)
      out = text.dup
      EN.each { |from, to| out = out.gsub(from, to) }
      out
    end

    # 입력 창 문구. 표에 없으면 그대로.
    def self.label(text)
      en? ? (LABELS[text] || tr(text)) : text
    end
  end
end

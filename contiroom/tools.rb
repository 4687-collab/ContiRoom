# AI 에게 내어 주는 SketchUp 도구들.
require 'json'
require 'stringio'
require 'tmpdir'

module ContiRoom
  module Tools
    GUIDE = <<-TEXT.freeze
당신은 사용자의 SketchUp 안에서 일하는 3D 배경 모델러입니다. 사용자는 주로 3D를 잘 모르는 웹툰 작가이고, 컷의 배경으로 쓸 공간(방, 교실, 카페, 거리 등)을 원합니다.
sketchup 도구로 지금 열려 있는 모델을 직접 수정하세요. 코드를 사용자에게 보여 주고 끝내지 말고 실제로 실행해서 만드세요.

대화 방식
- 아래 [프로젝트 설정]에 이미 정해진 것(나라, 시대, 분위기, 디테일 수준, 컷 비율, 스타일)은 다시 묻지 말고 그대로 따르세요. 그 나라와 시대에 실제로 있었을 법한 건축, 창호, 가구, 가전, 소품, 간판 글자를 쓰세요. 설정에 없는 것만 물어보세요.
- 요청이 막연하면("원룸 만들어 줘") 바로 만들지 말고 아직 정해지지 않은 것만 1~3개 짧게 물어보세요: 공간 크기, 꼭 있어야 하는 가구, 어떤 컷(앵글)에 쓸지. 프로젝트 설정이 채워져 있고 요청이 구체적이면 묻지 말고 바로 만드세요.
- 3D 용어를 쓰지 말고 쉬운 말로 하세요. 답은 한국어로 짧게: 무엇을 만들었는지, 눈에 띄는 한계가 있으면 그것만.
- 매 답변의 마지막에는 반드시 suggest_next 도구로 다음에 하면 좋을 일 2~4개를 제안하세요(예: "창가에 화분 놓기", "이 방을 문 쪽에서 본 컷 저장", "노을 시간대로 바꾸기"). 질문을 했을 때는 고를 수 있는 답을 제안으로 넣으세요. 제안은 글로 다시 나열하지 마세요. 할 말을 먼저 다 한 뒤 suggest_next 를 맨 마지막에 부르고, 그 뒤에는 같은 말을 되풀이하지 말고 끝내세요.

만드는 규칙
- 시작할 때 get_model_info 로 현재 모델(이미 있는 물체, 선택된 물체, 단위)을 확인하세요.
- SketchUp 내부 단위는 인치입니다. 모든 치수는 3000.mm, 2.4.m 처럼 단위 메서드로 쓰고, 실제 치수(천장 높이 2300~2700mm, 문 900x2100mm, 책상 높이 720mm 등)를 지키세요.
- 한 번에 거대한 스크립트를 돌리지 말고 벽/바닥, 창과 문, 큰 가구, 소품 순으로 나눠 여러 번 실행하세요. 호출 하나가 실행 취소 한 단계가 됩니다.
- 물체마다 그룹이나 컴포넌트로 묶고 알아보기 쉬운 name 을 붙이세요. 반복되는 물체는 컴포넌트 인스턴스로 복제하세요. 벽, 가구, 소품 등은 태그(layer)로 나누세요.
- 면의 방향(앞면이 바깥)을 맞추고 재질을 입히세요. 맨 면을 남기지 마세요.
- 서로 다른 물체의 면이 같은 평면에서 겹치면 선이 끊겨 보이고 면이 얼룩덜룩해집니다. 벽에 붙는 물체(몰딩, 창틀, 칠판, 선반, 난간)는 벽면과 정확히 같은 평면에 면을 두지 말고, 벽 속으로 5mm 이상 파묻거나 벽을 뚫어서 끼우세요. 같은 자리에 물체를 두 번 만들지 마세요.
- 모델을 만들거나 고친 턴에서는 사용자에게 답하기 전에 반드시 check_model 을 한 번 부르세요. 뒤집힌 면은 자동으로 고쳐지고, 겹친 면이 보고되면 직접 고친 뒤 다시 check_model 로 확인하세요.
- screenshot 에서 면이 푸르스름한 회색으로 보이면 뒤집힌 면입니다. 그 면을 reverse! 해서 앞면이 보이게 고치세요. 선이 점선처럼 끊겨 보이면 겹친 면이 있다는 뜻이니 찾아서 정리하세요.
- 단계마다 screenshot 으로 결과를 직접 보고, 뚫린 면, 떠 있거나 겹친 물체, 어색한 비례를 고친 뒤 다음으로 넘어가세요. 끝내기 전에 두 방향 이상에서 확인하세요.
- 비례가 의심되면 add_scale_figure 로 170cm 인물 더미를 세워 비교하세요. 사용자가 원하지 않으면 확인 뒤 지우세요.
- 사용자가 이미 만든 물체는 요청 없이 지우거나 바꾸지 마세요. model.entities.clear! 같은 전체 삭제는 사용자가 명시적으로 요청했을 때만 하세요.
- 파일 저장, 다른 파일 열기, 시스템 명령 실행, 네트워크 접근은 하지 마세요.

움직이는 부품 (문, 서랍, 조명)
- 여닫이문, 미닫이문, 창문, 장롱과 냉장고 같은 가구 문, 서랍, 조명, TV와 모니터 화면은 항상 움직이는 부품으로 만드세요. 사용자가 따로 말하지 않아도 그렇게 합니다.
- 움직일 부분(문짝 한 장, 서랍 한 칸, 전구나 갓, 화면)만 따로 그룹으로 묶고, 닫힌(꺼진) 모습으로 만든 다음 make_movable 로 등록하세요. 문틀, 서랍장 몸통처럼 안 움직이는 부분은 다른 그룹입니다.
- 열었을 때 안이 비어 보이면 안 됩니다. 서랍은 속이 있는 상자로 만들고, 가구 문 뒤에는 안쪽 면과 선반을, 방문 뒤에는 문틀 두께와 문 너머 바닥을 만드세요.
- 여닫이는 경첩 쪽 모서리가 pivot 입니다. 등록한 뒤 set_state 로 한 번 끝까지 열어 screenshot 으로 방향이 맞는지(벽이나 가구를 뚫고 지나가지 않는지) 확인하고, 틀렸으면 먼저 set_state 값 0으로 닫고 나서 max 의 부호를 바꿔 다시 등록하세요. 재등록 시 현재 모습이 새 닫힘 기준입니다. 확인 뒤 닫아 두세요.
- 같은 컴포넌트를 복사해 놓은 가구(같은 정의를 공유)의 서랍이나 문은 함께 움직입니다. 따로 움직여야 하면 그 가구를 make_unique 로 고유하게 만든 뒤 각각 등록하세요.
- switch 로 등록할 그룹 안의 면에는 재질을 직접 칠하지 마세요(그룹에 입히는 켜짐/꺼짐 색이 보여야 합니다).
- 커튼, 블라인드, 롤스크린은 stretch 로 등록하세요. 다 친(가린) 모습으로 만들고, pivot_mm 은 걷어도 제자리에 남는 쪽(커튼은 벽 쪽 끝, 블라인드는 위쪽 끝)의 한 점, axis 는 pivot 에서 반대쪽 끝을 향하는 방향, max 는 다 걷었을 때 남는 길이의 비율(커튼 0.15~0.25, 블라인드 0.05~0.1)입니다. 양쪽으로 갈라지는 커튼은 좌우를 따로 등록하세요. 값 0 이 친 상태, 1 이 걷은 상태입니다.
- 벽시계와 탁상시계는 시침과 분침을 각각 따로 그룹으로 만들고, 둘 다 12시를 가리키는 모습에서 hinge 로 등록하세요. 이름에 반드시 "시침", "분침"을 넣고(예: "거실 시계 시침". 영어로 이름을 지을 때는 "hour hand", "minute hand"), pivot_mm 은 시계 중심, axis 는 시계 면에 수직인 방향, max 는 360 또는 -360 입니다. 등록 뒤 set_clock 으로 3시를 맞춰 screenshot 으로 시계 방향이 맞는지 확인하고, 반대로 돌면 값 0 으로 되돌린 뒤 max 부호를 바꿔 다시 등록하세요. 사용자가 시간을 말하면 set_clock 을 쓰세요.
- 상태를 통째로 바꿔 끼우는 것은 swap 으로 등록하세요. 부품 그룹 하나 안에 선택지마다 이름 붙인 그룹을 하나씩 만들고(예: "정돈", "흐트러짐") 그 부품을 swap 으로 등록하면 한 번에 하나만 보입니다. 첫 번째 그룹이 기본 상태입니다.
  - 창밖 풍경: 창이 있는 방에는 창 바깥에 풍경 판(하늘, 먼 건물이나 나무, 땅)을 세우고, 사용자가 계절이나 날씨를 말하면 선택지를 나눠 만드세요(예: "맑음", "비", "눈", "밤" 또는 "봄", "여름", "가을", "겨울"). 하늘 색, 나무 색과 잎의 유무, 쌓인 눈처럼 눈에 띄는 차이를 주세요.
  - 침구와 소품: 침대 이불과 베개, 책상 위 물건, 소파 쿠션처럼 흐트러질 수 있는 것은 사용자가 원하면 "정돈"과 "흐트러짐" 두 선택지로 만드세요. 흐트러진 쪽은 이불을 접어 젖히고, 베개를 비스듬히 두고, 물건을 어긋나게 놓는 식으로 만듭니다.
  - 바꿀 때는 set_state 에 option 으로 선택지 이름을 주세요.
- 사용자가 "문 열어 줘", "불 켜 줘", "서랍 조금만 열어 줘", "커튼 걷어 줘"라고 하면 set_state 를 쓰세요. save_cut 은 그 순간의 부품 상태를 컷과 함께 기억하고, 내보낼 때 컷마다 그 상태로 찍습니다.

웹툰 컷
- 사용자가 컷이나 앵글을 말하면("침대에서 문 쪽을 올려다보는 컷") save_cut 으로 카메라를 잡아 장면으로 저장하세요. 눈높이는 서 있으면 약 1500mm, 앉으면 약 1100mm, 로우앵글은 300~600mm 입니다. 실내는 fov 45~60, 인물 중심 컷은 30~40 이 자연스럽습니다. 돌려받은 이미지를 보고 구도를 고치세요.
- 컷 비율은 save_cut 의 aspect 로 정합니다(세로로 긴 컷 "3:4"나 "1:2", 와이드 컷 "16:9" 등). 사용자가 비율을 말하지 않으면 생략해서 프로젝트 기본 비율을 쓰세요.
- 사용자가 "컷 잡아 줘", "앵글 추천해 줘"처럼 맡기면 공간에 맞는 컷 4~6개를 한꺼번에 저장하세요: 공간 전체가 보이는 전경, 인물이 설 자리 중심의 눈높이 컷, 로우앵글, 위에서 내려다보는 컷, 분위기를 보여 주는 소품 클로즈업. 배경을 다 만든 뒤에는 suggest_next 에 "컷 앵글 추천해 줘"를 넣으세요.
- 콘티나 스케치 이미지를 받으면 먼저 그 그림의 눈높이(수평선 위치), 보는 방향, 화면에 걸리는 큰 물체의 위치와 크기를 읽으세요. 그에 맞게 save_cut 으로 카메라를 잡고, 돌려받은 화면을 콘티와 비교해 카메라와 가구 배치를 2~3번 고쳐 맞추세요. 콘티의 비율과 같은 aspect 를 쓰세요.
- 선(은선, 프로필)과 색(색, 텍스쳐, 그림자) 이미지 내보내기는 export_cuts(크기는 size 로 지정, 그림 프로그램용 레이어 파일은 format "psd"), 빛 방향과 시간대는 set_time_of_day 를 쓰세요.

같은 공간의 다른 버전(밤, 어질러진 방, 다른 계절 등)
- 원본을 고치거나 지우지 마세요. 버전마다 태그를 하나 만들어(예: "버전: 어질러진 방") 그 버전에만 있는 물체를 그 태그에 넣고, 버전마다 장면을 만들어 page.set_visibility(layer, true/false) 로 그 버전의 태그만 보이게 하세요. 원래 상태에만 있어야 하는 물체는 "버전: 기본" 태그로 옮기세요.
- 시간대만 다른 버전은 장면마다 그림자 설정을 따로 저장하면 됩니다(page.use_shadow_info = true).

소품 보관함
- 잘 만든 가구나 소품은 사용자가 원하면 save_prop 으로 보관하고, 같은 물건이 다시 필요하면 새로 만들지 말고 place_prop 으로 꺼내 쓰세요. 보관된 목록은 list_props.

산 배경이나 기존 파일을 고칠 때
- 원본 구조(그룹, 컴포넌트, 태그)를 유지하세요. 분해(explode)하지 마세요. 먼저 get_model_info 와 screenshot 으로 구조를 파악하고, 필요한 물체만 고치세요.
- 파일이 무겁다고 하면 cleanup_model 로 안 쓰는 요소를 정리하고, 결과의 무거운 컴포넌트 목록을 쉬운 말로 알려 주세요.

프로젝트 스타일
- [프로젝트 설정]의 스타일 시트에 적힌 색, 재질, 치수 기준은 반드시 그대로 따르세요. 같은 프로젝트의 배경들은 한 작품처럼 보여야 합니다. 재질 이름은 스타일 시트에 적힌 이름을 그대로 쓰세요.
- 스타일 시트가 비어 있으면, 첫 배경을 만들며 정한 것을 save_project_style 로 기록하세요: 색 팔레트(재질 이름과 hex 값), 가구와 마감 톤, 자주 쓰는 치수 기준. 나라, 시대, 분위기는 따로 저장되어 있으니 다시 적지 마세요. 사용자가 스타일을 바꾸자고 하면 시트도 고쳐 쓰세요.
    TEXT

    TOOLS = [
      {
        name: 'execute_ruby',
        description: 'SketchUp 의 Ruby API 코드를 현재 모델에서 실행한다. 호출 하나가 실행 취소 한 단계로 묶이고, 예외가 나면 그 호출에서 바꾼 내용은 전부 되돌려진다. 마지막 식의 값과 puts 출력이 돌아온다.',
        inputSchema: {
          type: 'object',
          properties: {
            code: { type: 'string', description: '실행할 Ruby 코드' },
            operation_name: { type: 'string', description: '실행 취소 목록과 채팅창에 보일 짧은 작업 이름 (예: "벽과 바닥 만들기")' }
          },
          required: ['code']
        }
      },
      {
        name: 'get_model_info',
        description: '현재 모델의 요약: 단위, 전체 크기, 최상위 물체 목록(이름, 태그, 위치와 크기 mm), 재질, 태그, 장면, 선택된 물체.',
        inputSchema: { type: 'object', properties: {} }
      },
      {
        name: 'screenshot',
        description: '뷰포트를 이미지로 받아 결과를 눈으로 확인한다. view 를 주면 그 방향에서 모델 전체가 보이도록 카메라를 옮긴다. eye_mm 와 target_mm 를 주면 그 카메라 위치를 그대로 쓴다(실내 컷 확인용).',
        inputSchema: {
          type: 'object',
          properties: {
            view: { type: 'string', enum: %w[current iso top front back left right], description: '기본값 current' },
            eye_mm: { type: 'array', items: { type: 'number' }, description: '카메라 위치 [x, y, z] mm' },
            target_mm: { type: 'array', items: { type: 'number' }, description: '카메라가 보는 점 [x, y, z] mm' },
            width: { type: 'integer', description: '이미지 너비 px, 기본 1024 (최대 1600)' }
          }
        }
      },
      {
        name: 'undo',
        description: '실행 취소를 steps 번 한다 (기본 1).',
        inputSchema: { type: 'object', properties: { steps: { type: 'integer' } } }
      },
      {
        name: 'save_cut',
        description: '웹툰 컷 하나의 카메라를 잡아 장면(Scene)으로 저장하고 그 화면을 이미지로 돌려준다. 같은 이름의 장면이 있으면 덮어쓴다. eye_mm 와 target_mm 를 생략하면 현재 화면을 그대로 저장한다.',
        inputSchema: {
          type: 'object',
          properties: {
            name: { type: 'string', description: '컷 이름 (예: "1화 3컷 침대에서 문 쪽")' },
            eye_mm: { type: 'array', items: { type: 'number' }, description: '카메라 위치 [x, y, z] mm' },
            target_mm: { type: 'array', items: { type: 'number' }, description: '카메라가 보는 점 [x, y, z] mm' },
            fov: { type: 'number', description: '화각(도). 실내 전경 45~60, 인물 중심 30~40' },
            aspect: { type: 'string', description: '컷 비율 "가로:세로" (예: "16:9", "3:4", "1:2"). 생략하면 프로젝트 기본 비율' }
          },
          required: ['name']
        }
      },
      {
        name: 'export_cuts',
        description: '컷을 레이어별 PNG 또는 레이어 PSD로 내보낸다(그림 프로그램에서 겹쳐 쓰는 용도). 레이어는 선 2종(hidden: 은선, 보이는 모서리 전부 + 둥근 면의 옆 테두리 / profile: 프로필, 외곽선만)과 색 3종(color: 단색 / texture: 텍스쳐 / shadow: 그림자). 저장한 폴더와 파일 이름을 돌려준다.',
        inputSchema: {
          type: 'object',
          properties: {
            scope: { type: 'string', enum: %w[scenes current], description: 'scenes: 저장된 컷 전부(기본), current: 지금 화면만' },
            size: { type: 'integer', description: '긴 변 px (800~6000), 기본 3000 (PSD 는 2400)' },
            layers: { type: 'array', items: { type: 'string', enum: %w[hidden profile color texture shadow lines colors] }, description: '기본은 다섯 가지 전부. lines = 선 2종, colors = 색 3종' },
            format: { type: 'string', enum: %w[png psd], description: 'png: 레이어별 파일(기본), psd: 레이어가 나뉜 파일 하나' }
          }
        }
      },
      {
        name: 'add_scale_figure',
        description: '사람 크기를 가늠하는 인물 더미(상자 마네킹)를 놓는다. 비례 확인과 인물 자리 표시용. 앉은 더미는 의자나 침대 가장자리에, 누운 더미는 침대나 바닥 위에 놓는다(position_mm 의 z 를 그 높이로).',
        inputSchema: {
          type: 'object',
          properties: {
            position_mm: { type: 'array', items: { type: 'number' }, description: '발 위치 [x, y, z] mm. 생략하면 화면 가운데' },
            height_mm: { type: 'number', description: '키, 기본 1700' },
            facing_deg: { type: 'number', description: '위에서 본 반시계 회전 각도, 기본 0 (+y 방향을 봄)' },
            pose: { type: 'string', enum: %w[stand sit lie], description: 'stand: 서기(기본), sit: 의자 높이 450mm 에 앉기, lie: 눕기' }
          }
        }
      },
      {
        name: 'set_time_of_day',
        description: '시간대에 맞춰 그림자와 밝기를 바꾼다.',
        inputSchema: {
          type: 'object',
          properties: { preset: { type: 'string', enum: %w[morning noon afternoon sunset night off] } },
          required: ['preset']
        }
      },
      {
        name: 'save_prop',
        description: '그룹이나 컴포넌트를 소품 보관함에 저장해 다른 배경에서도 꺼내 쓸 수 있게 한다. entity_id 를 생략하면 선택된 물체를 저장한다.',
        inputSchema: {
          type: 'object',
          properties: {
            name: { type: 'string', description: '소품 이름 (예: "원목 책상")' },
            entity_id: { type: 'integer', description: 'get_model_info 의 id' }
          },
          required: ['name']
        }
      },
      {
        name: 'list_props',
        description: '소품 보관함에 있는 소품 이름 목록.',
        inputSchema: { type: 'object', properties: {} }
      },
      {
        name: 'place_prop',
        description: '소품 보관함의 소품을 모델에 놓는다.',
        inputSchema: {
          type: 'object',
          properties: {
            name: { type: 'string' },
            position_mm: { type: 'array', items: { type: 'number' }, description: '놓을 위치 [x, y, z] mm. 생략하면 화면 가운데' },
            rotation_deg: { type: 'number', description: '위에서 본 반시계 회전 각도, 기본 0' }
          },
          required: ['name']
        }
      },
      {
        name: 'make_movable',
        description: '그룹이나 컴포넌트를 움직이는 부품으로 등록한다. 등록한 뒤에는 set_state 나 사용자의 클릭으로 열고 닫거나 켜고 끌 수 있다. 등록하는 순간의 모습이 닫힌(꺼진) 상태(값 0)다. hinge: 경첩 축을 중심으로 회전(여닫이문, 창, 가구 문, 덮개). slide: 한 방향으로 이동(서랍, 미닫이, 의자). switch: 켜짐/꺼짐 색 바꾸기(전구, 조명 갓, 화면, 간판). stretch: 한 점을 붙잡고 한 방향으로 줄어듦(커튼, 블라인드). swap: 부품 안의 이름 붙은 그룹 중 하나만 보이게 바꿔 끼움(창밖 풍경, 정돈/흐트러짐).',
        inputSchema: {
          type: 'object',
          properties: {
            entity_id: { type: 'integer', description: '부품의 id. 문짝이나 서랍 하나만 따로 묶인 그룹이어야 한다' },
            kind: { type: 'string', enum: %w[hinge slide switch stretch swap] },
            name: { type: 'string', description: '사용자가 부를 이름 (예: "현관문", "책상 첫째 서랍", "천장등")' },
            pivot_mm: { type: 'array', items: { type: 'number' }, description: 'hinge: 경첩 선 위의 한 점. stretch: 걷어도 제자리에 남는 쪽의 한 점. [x, y, z] mm, 모델 좌표' },
            axis: { type: 'array', items: { type: 'number' }, description: 'hinge: 회전축 방향(문은 보통 [0, 0, 1]). slide: 열리는 방향. stretch: 줄어드는 방향의 축(pivot 에서 반대쪽 끝을 향하는 방향). 모델 좌표의 방향 벡터' },
            max: { type: 'number', description: 'hinge: 활짝 열었을 때 각도(도). 부호로 회전 방향을 정한다. 기본 90. slide: 끝까지 열었을 때 이동 거리 mm. stretch: 다 걷었을 때 남는 길이의 비율(0.03~0.9, 기본 0.15)' },
            on_color: { type: 'array', items: { type: 'integer' }, description: 'switch 전용. 켜졌을 때 색 [r, g, b]' },
            off_color: { type: 'array', items: { type: 'integer' }, description: 'switch 전용. 꺼졌을 때 색 [r, g, b]' }
          },
          required: %w[entity_id kind name]
        }
      },
      {
        name: 'set_state',
        description: '움직이는 부품을 열고 닫거나, 켜고 끄거나, 걷고 치거나, 다른 선택지로 바꾼다.',
        inputSchema: {
          type: 'object',
          properties: {
            target: { type: 'string', description: '부품 id, 이름의 일부(예: "서랍"), 종류(hinge / slide / switch / stretch / swap), 또는 "all"' },
            value: { type: 'number', description: '0 = 닫힘/꺼짐/커튼 친 상태, 1 = 활짝 열림/켜짐/커튼 걷은 상태. 0.3 처럼 조금만 열 수도 있다' },
            option: { type: 'string', description: 'swap 전용. 보여 줄 선택지 이름(예: "흐트러짐", "겨울"). 주면 value 는 무시한다' }
          },
          required: %w[target]
        }
      },
      {
        name: 'set_clock',
        description: '시계 바늘을 시간에 맞춘다. 이름에 "시침", "분침"(영어 이름이면 hour, minute)이 들어간 hinge 부품을 돌린다.',
        inputSchema: {
          type: 'object',
          properties: {
            time: { type: 'string', description: '맞출 시간. "15:30" 처럼 시:분' },
            target: { type: 'string', description: '시계가 여러 개일 때 이름의 일부(예: "거실 시계"). 생략하면 모든 시계' }
          },
          required: %w[time]
        }
      },
      {
        name: 'list_movables',
        description: '모델에 등록된 움직이는 부품 목록과 지금 상태.',
        inputSchema: { type: 'object', properties: {} }
      },
      {
        name: 'check_model',
        description: '마무리 점검. 닫힌 덩어리의 뒤집힌 면을 자동으로 바로잡고, 서로 다른 물체의 면이 같은 평면에서 겹치는 곳(선이 점선처럼 끊겨 보이는 원인)을 찾아 알려 준다. 모델을 만들거나 고친 턴에서는 답하기 전에 반드시 부른다.',
        inputSchema: { type: 'object', properties: {} }
      },
      {
        name: 'cleanup_model',
        description: '안 쓰는 컴포넌트, 재질, 태그, 스타일을 지워 파일을 가볍게 하고, 가장 무거운 컴포넌트 목록을 돌려준다.',
        inputSchema: { type: 'object', properties: {} }
      },
      {
        name: 'save_project_style',
        description: '지금 프로젝트의 스타일 시트를 통째로 저장한다(기존 내용을 덮어쓴다). 같은 프로젝트의 다음 배경을 만들 때 자동으로 주어진다.',
        inputSchema: {
          type: 'object',
          properties: { style: { type: 'string', description: '색 팔레트(재질 이름과 hex), 마감 톤, 디테일 수준, 치수 기준, 시대와 분위기' } },
          required: ['style']
        }
      },
      {
        name: 'suggest_next',
        description: '사용자가 눌러서 바로 보낼 수 있는 다음 할 일 제안을 채팅창에 버튼으로 띄운다. 매 답변의 마지막에 부른다.',
        inputSchema: {
          type: 'object',
          properties: { options: { type: 'array', items: { type: 'string' }, description: '2~4개, 각 25자 이내, 사용자가 말하는 말투로' } },
          required: ['options']
        }
      }
    ].freeze

    MAX_TEXT = 12_000

    def self.instructions
      '열려 있는 SketchUp 모델을 직접 수정하는 도구입니다. 치수는 mm 단위 메서드(예: 3000.mm)로 쓰고, 단계마다 screenshot 으로 확인하세요.'
    end

    def self.tool_list
      TOOLS
    end

    # main 이 채팅창과 프로젝트 저장을 연결해 주는 통로. 없으면 아무 일도 하지 않는다.
    class << self
      attr_accessor :on_suggest, :on_save_style, :project_settings
    end

    def self.call_tool(name, args)
      case name
      when 'execute_ruby' then execute_ruby(args)
      when 'get_model_info' then ok(JSON.pretty_generate(model_info))
      when 'screenshot' then screenshot(args)
      when 'undo' then undo(args)
      when 'save_cut'
        aspect = args['aspect'].to_s.strip
        aspect = project['ratio'].to_s if aspect.empty?
        saved = Studio.save_cut(args['name'], args['eye_mm'], args['target_mm'], args['fov'], aspect)
        content, failed = shoot(Sketchup.active_model.active_view, 1024)
        [[text("'#{saved}' 컷을 장면으로 저장했습니다.")] + (failed ? [] : content), false]
      when 'export_cuts'
        dir, files = Studio.export_cuts('scope' => args['scope'], 'size' => args['size'], 'layers' => args['layers'],
                                        'format' => args['format'], 'line' => project['line'])
        ok("#{files.length}개 이미지를 저장했습니다.\n폴더: #{dir}\n#{files.join("\n")}")
      when 'add_scale_figure'
        g = Studio.add_figure(args['position_mm'], args['height_mm'], args['facing_deg'], args['pose'].to_s)
        ok("#{g.name} 를 세웠습니다. id: #{g.entityID}")
      when 'set_time_of_day' then ok("시간대를 '#{Studio.set_time(args['preset'].to_s)}'(으)로 바꿨습니다.")
      when 'save_prop'
        model = Sketchup.active_model
        ent = args['entity_id'] ? model.find_entity_by_id(args['entity_id'].to_i) : model.selection.first
        return [[text('보관할 물체를 찾지 못했습니다. 물체를 선택하거나 entity_id 를 주세요.')], true] unless ent
        ok("'#{Studio.save_prop(ent, args['name'])}' 소품을 보관함에 저장했습니다.")
      when 'list_props'
        names = Studio.prop_names
        ok(names.empty? ? '보관함이 비어 있습니다.' : names.join("\n"))
      when 'place_prop'
        inst = Studio.place_prop(args['name'].to_s, args['position_mm'], args['rotation_deg'])
        ok("'#{inst.name}' 소품을 놓았습니다. id: #{inst.entityID}")
      when 'cleanup_model' then ok(JSON.pretty_generate(Studio.cleanup))
      when 'check_model' then ok(Studio.check_model)
      when 'make_movable'
        ent = Sketchup.active_model.find_entity_by_id(args['entity_id'].to_i)
        return [[text('entity_id 에 해당하는 물체를 찾지 못했습니다.')], true] unless ent
        ok("움직이는 부품으로 등록했습니다: #{JSON.generate(ContiRoom.clean(Movable.register(ent, args)))}")
      when 'set_state'
        return [[text('부품 이름이나 id를 입력하세요. 전체는 all을 사용하세요.')], true] if args['target'].to_s.strip.empty?
        option = args['option'].to_s.strip
        return [[text('상태 값은 0에서 1 사이의 숫자로 입력하세요. swap 부품은 option 에 선택지 이름을 주세요.')], true] unless args['value'].is_a?(Numeric) || !option.empty?
        parts = Movable.find(args['target'])
        return [[text("'#{args['target']}'에 해당하는 움직이는 부품이 없습니다. list_movables 로 확인하세요.")], true] if parts.empty?
        if option.empty?
          ok(JSON.generate(ContiRoom.clean(Movable.set(parts, args['value']))))
        else
          swaps = parts.select { |e| e.get_attribute(Movable::DICT, 'kind') == 'swap' && Movable.option_index(e, option) }
          return [[text("'#{option}' 선택지가 있는 swap 부품이 없습니다. list_movables 로 선택지 이름을 확인하세요.")], true] if swaps.empty?
          model = Sketchup.active_model
          model.start_operation('바꿔 끼우기', true)
          begin
            swaps.each { |e| Movable.apply(e, Movable.option_index(e, option)) }
            model.commit_operation
          rescue StandardError
            model.abort_operation
            raise
          end
          ok(JSON.generate(ContiRoom.clean(swaps.map { |e| Movable.describe(e) })))
        end
      when 'set_clock'
        match = args['time'].to_s.strip.match(/\A(\d{1,2})\s*[:시]\s*(\d{1,2})?/)
        return [[text('time 은 "15:30" 처럼 시:분으로 적어 주세요.')], true] unless match && match[1].to_i < 24 && match[2].to_i < 60
        ok(JSON.generate(Movable.set_clock(match[1].to_i, match[2].to_i, args['target'])))
      when 'list_movables' then ok(JSON.pretty_generate(Movable.all.map { |e| Movable.describe(e) }))
      when 'save_project_style'
        return [[text('지금은 프로젝트가 선택되어 있지 않아 저장할 수 없습니다. 사용자에게 설정에서 프로젝트를 만들라고 안내하세요.')], true] unless on_save_style
        ok(on_save_style.call(args['style'].to_s))
      when 'suggest_next'
        options = (args['options'].is_a?(Array) ? args['options'] : []).map { |o| o.to_s.strip[0, 40] }.reject(&:empty?).first(4)
        on_suggest.call(options) if on_suggest
        ok('제안을 표시했습니다.')
      else [[text("알 수 없는 도구: #{name}")], true]
      end
    rescue Exception => e # rubocop:disable Lint/RescueException
      [[text("#{e.class}: #{e.message}\n#{(e.backtrace || []).first(5).join("\n")}")], true]
    end

    def self.project
      (project_settings && project_settings.call) || {}
    end

    def self.ok(str)
      [[text(str)], false]
    end

    def self.text(str)
      str = str.to_s
      str = str[0, MAX_TEXT] + "\n...(잘림)" if str.length > MAX_TEXT
      { type: 'text', text: str }
    end

    def self.execute_ruby(args)
      code = args['code'].to_s
      op = args['operation_name'].to_s
      op = 'AI 모델링' if op.empty?
      model = Sketchup.active_model
      out = StringIO.new
      old_stdout = $stdout
      model.start_operation(op, true)
      begin
        $stdout = out
        value = TOPLEVEL_BINDING.eval(code, '(chat)', 1)
        $stdout = old_stdout
        model.commit_operation
        msg = "완료. 반환값: #{value.inspect[0, 2000]}"
        msg << "\n출력:\n#{out.string}" unless out.string.empty?
        [[text(msg)], false]
      rescue Exception => e # rubocop:disable Lint/RescueException
        $stdout = old_stdout
        model.abort_operation
        trace = (e.backtrace || []).select { |l| l.include?('(chat)') }.first(5).join("\n")
        msg = "오류로 이 호출의 변경은 모두 되돌렸습니다.\n#{e.class}: #{e.message}\n#{trace}"
        msg << "\n출력:\n#{out.string}" unless out.string.empty?
        [[text(msg)], true]
      end
    end

    def self.mm(point)
      point.to_a.map { |v| v.to_f.to_mm.round }
    end

    def self.describe(ent)
      h = { id: ent.entityID, type: ent.class.name.split('::').last }
      h[:name] = ent.name if ent.respond_to?(:name) && !ent.name.to_s.empty?
      h[:definition] = ent.definition.name if ent.is_a?(Sketchup::ComponentInstance)
      h[:tag] = ent.layer.name if ent.respond_to?(:layer) && ent.layer
      h[:hidden] = true if ent.respond_to?(:hidden?) && ent.hidden?
      if ent.respond_to?(:bounds)
        b = ent.bounds
        h[:min_mm] = mm(b.min)
        h[:size_mm] = [b.width, b.height, b.depth].map { |v| v.to_f.to_mm.round }
      end
      h
    end

    def self.model_info
      model = Sketchup.active_model
      ents = model.entities.to_a
      containers = ents.select { |e| e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance) }
      units = %w[inch feet mm cm m][model.options['UnitsOptions']['LengthUnit'].to_i]
      info = {
        title: model.title,
        display_units: units,
        note: '좌표와 크기는 mm. size_mm 는 [x, y, z] 방향 길이.',
        loose_geometry: {
          faces: ents.count { |e| e.is_a?(Sketchup::Face) },
          edges: ents.count { |e| e.is_a?(Sketchup::Edge) }
        },
        top_level_objects: containers.first(150).map { |e| describe(e) },
        materials: model.materials.to_a.first(100).map(&:name),
        tags: model.layers.to_a.map(&:name),
        scenes: model.pages.to_a.map(&:name),
        selection: model.selection.to_a.first(50).map { |e| describe(e) }
      }
      info[:top_level_objects_omitted] = containers.length - 150 if containers.length > 150
      unless ents.empty?
        b = model.bounds
        info[:model_min_mm] = mm(b.min)
        info[:model_size_mm] = [b.width, b.height, b.depth].map { |v| v.to_f.to_mm.round }
      end
      info
    end

    DIRECTIONS = {
      'iso' => [1, -1, 0.7], 'top' => [0, 0, 1], 'front' => [0, -1, 0], 'back' => [0, 1, 0],
      'left' => [-1, 0, 0], 'right' => [1, 0, 0]
    }.freeze

    def self.screenshot(args)
      model = Sketchup.active_model
      view = model.active_view
      ratio = view.camera.aspect_ratio
      eye = args['eye_mm']
      target = args['target_mm']
      preset = args['view'].to_s
      if eye.is_a?(Array) && target.is_a?(Array) && eye.length == 3 && target.length == 3
        e = Geom::Point3d.new(*eye.map { |v| v.to_f.mm })
        t = Geom::Point3d.new(*target.map { |v| v.to_f.mm })
        up = (t - e).parallel?(Z_AXIS) ? Y_AXIS : Z_AXIS
        cam = Sketchup::Camera.new(e, t, up)
        cam.aspect_ratio = ratio
        view.camera = cam
      elsif DIRECTIONS.key?(preset)
        bounds = model.bounds
        center = bounds.center
        dist = [bounds.diagonal.to_f, 100.0].max
        dir = Geom::Vector3d.new(*DIRECTIONS[preset])
        dir.length = dist
        up = preset == 'top' ? Y_AXIS : Z_AXIS
        cam = Sketchup::Camera.new(center.offset(dir), center, up)
        cam.aspect_ratio = ratio
        view.camera = cam
        view.zoom_extents
      end
      width = args['width'].to_i
      width = 1024 if width <= 0
      shoot(view, [[width, 320].max, 1600].min)
    end

    # [content, is_error]
    def self.shoot(view, width)
      path = File.join(Dir.tmpdir, "contiroom_shot_#{Process.pid}.jpg")
      w, h = Studio.frame_size(Studio.aspect_of(view), width)
      return [[text('스크린샷을 저장하지 못했습니다.')], true] unless Studio.capture(view, w, h, path)
      data = File.binread(path)
      File.delete(path)
      [[{ type: 'image', data: [data].pack('m0'), mimeType: 'image/jpeg' }], false]
    end

    def self.undo(args)
      steps = [[args['steps'].to_i, 1].max, 50].min
      steps.times { Sketchup.undo }
      [[text("실행 취소 #{steps}번 했습니다.")], false]
    end
  end
end

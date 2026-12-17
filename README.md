# 콘티룸 (ContiRoom)

말로 만드는 웹툰 배경. Chat-to-scene modeling for SketchUp.

SketchUp 안에 채팅창을 띄우고, 말로 설명하면 AI(Claude Code 또는 Codex)가 열려 있는 모델에 직접 배경을 만들어 주는 확장입니다.

## 필요한 것

- SketchUp 2019 이상 (Windows / macOS)
- 아래 둘 중 하나 (구독이나 API 요금은 별도)
  - Claude Code 설치 + 터미널에서 `claude` 를 한 번 실행해 로그인
  - Codex CLI 설치 + 터미널에서 `codex login` 으로 ChatGPT 계정 로그인

## 설치

1. SketchUp → 확장 프로그램 관리자(Extension Manager) → 확장 프로그램 설치 → `contiroom.rbz` 선택
2. 메뉴 확장 프로그램(Extensions) → 콘티룸 (ContiRoom)

## 사용

- 채팅창을 열면 AI 가 무엇을 만들지 묻습니다. 시작 버튼(원룸, 교실 등)을 누르거나 직접 설명하세요. 막연한 요청이면 AI 가 몇 가지 되묻고, 답변 끝에는 다음 할 일을 버튼으로 제안합니다.
- 물체를 선택한 뒤 "이거 더 크게" 처럼 말할 수 있습니다.
- `이미지` 버튼이나 붙여넣기로 참고 이미지를 첨부할 수 있습니다.
- AI 의 도구 호출 하나가 실행 취소(Ctrl+Z) 한 단계입니다.

### 웹툰 작업용 기능

| 기능 | 쓰는 법 |
| --- | --- |
| 프로젝트 설정 | `설정` → `새 프로젝트`. 나라, 시대, 분위기, 디테일 수준, 기본 컷 비율, 선 굵기, 스타일 시트를 정해 두면 그 프로젝트의 배경은 다시 묻지 않고 그대로 만듦 |
| 컷 저장 | "침대에서 문 쪽을 올려다보는 컷 저장해 줘" / "컷 앵글 추천해 줘" → 카메라를 잡아 장면(Scene)으로 저장 |
| 컷 비율 | `컷 비율` 목록 → 화면에 그 비율의 틀이 표시되고, 저장과 내보내기에 그대로 적용 |
| 컷 내보내기 | `컷 내보내기` 목록 → 컷마다 선 / 색 / 그림자 PNG, 또는 레이어가 나뉜 PSD (모델 파일 옆 `파일이름_컷` 폴더) |
| 인물 더미 | `인물 더미` 목록 → 서 있는 / 앉은 / 누운 170cm 마네킹 |
| 움직이는 부품 | 문, 서랍, 조명, 화면은 열고 닫거나 켜고 끌 수 있게 만들어짐. "문 열어 줘"라고 말하거나 `열기·켜기` 버튼을 누른 뒤 화면에서 클릭. 컷마다 상태가 기억됨 |
| 마무리 점검 | 모델을 만든 뒤 뒤집힌 면을 자동으로 바로잡고 겹친 면을 찾아 고침 |
| 시간대 | `시간대` 목록 → 아침, 한낮, 오후, 해질녘, 밤 |
| 소품 보관함 | 물체 선택 후 `소품 보관` 버튼. 다른 배경에서 "원목 책상 놓아 줘" |
| 다른 버전 | "이 방의 어질러진 버전도 만들어 줘" → 원본은 두고 태그와 장면으로 버전을 나눔 |
| 콘티 맞추기 | 콘티 이미지를 첨부하고 "이 구도로 잡아 줘" |
| 모델 정리 | "파일이 무거워, 정리해 줘" → 안 쓰는 요소 삭제, 무거운 컴포넌트 안내 |
| 자동 백업 | 저장된 파일이면 AI 가 손대기 전에 `파일이름_백업` 폴더에 복사본을 남김 (10분에 한 번, 최근 10개) |
| 대화 이어가기 | 대화가 모델 파일별로 저장되어, 다음에 그 파일을 열고 채팅창을 켜면 이어짐 (저장된 파일만) |
| 더블체크 | `설정` 에서 켜면 만든 뒤 AI 가 스스로 2번 더 검수하고 고침 (사용량 많이 씀) |
| 화면 테마 | `설정` 에서 라이트(기본) / 다크 / 시스템 설정에 따름 |

`설정` 에서 AI 종류(Claude Code / Codex), 실행 파일 경로, 모델도 바꿀 수 있습니다. 기본값은 Claude Code 이고, AI 종류나 프로젝트를 바꾸면 대화는 새로 시작됩니다.

프로젝트 설정, 소품, 대화 기록은 `%APPDATA%/ContiRoom` (Mac: `~/Library/Application Support/ContiRoom`) 에 저장됩니다.

## 구조

| 파일 | 역할 |
| --- | --- |
| `contiroom/main.rb` | 메뉴, 채팅창(HtmlDialog), 타이머 루프 |
| `contiroom/mcp_server.rb` | SketchUp 안에서 도는 로컬 MCP 서버 (127.0.0.1, 임의 포트, 실행마다 새 토큰) |
| `contiroom/tools.rb` | AI 에게 주는 도구 18개와 작업 지침 |
| `contiroom/movable.rb` | 움직이는 부품(여닫이, 밀기, 켜고 끄기)과 클릭 도구 |
| `contiroom/studio.rb` | 컷 저장/내보내기, 인물 더미, 시간대, 소품 보관함, 정리, 프로젝트 저장 |
| `contiroom/agent.rb` | `claude -p` 또는 `codex exec` 를 헤드리스로 실행하고 출력을 읽어 옴 |
| `contiroom/ui/chat.html` | 채팅 UI |

## 주의

- 초기 버전입니다. 기능 대부분이 충분히 검증되지 않았고 오류가 날 수 있습니다.
- AI 가 작성한 Ruby 코드가 SketchUp 안에서 그대로 실행됩니다. 중요한 파일은 작업 전에 저장하고 복사본으로 작업하세요.
- 이 소프트웨어는 있는 그대로 제공되며, 사용으로 생긴 손해(모델 파일 손상, AI 사용 요금 등)는 사용자 책임입니다.
- SketchUp, ChatGPT, Codex, Claude 는 각 회사의 상표이며, 이 프로젝트는 그 회사들과 관계가 없습니다.

처음 쓰는 분은 `콘티룸_가이드.html` 을 브라우저로 열어 따라 하세요.

## 라이선스와 책임

Copyright (c) 2026 SchP

이 프로젝트는 [MIT 라이선스](LICENSE)로 공개합니다. 누구나 무료로 쓰고, 고치고, 다시 배포할 수 있습니다.

- **보증 없음**: 이 소프트웨어는 "있는 그대로" 제공됩니다. 원작자는 사용, 수정, 배포로 생긴 어떤 손해에도 책임지지 않습니다.
- **수정본과 재배포는 그렇게 한 사람의 책임**: 이 코드를 고치거나, 다른 것과 합치거나, 다시 배포하거나, 판매하는 경우 그 결과물과 그로 인해 생기는 모든 문제(저작권, 상표, 소비자 분쟁, 환불, 고객 지원 포함)는 그 행위를 한 사람이 책임집니다. 원작자는 그런 수정본이나 판매 상품과 관계가 없고, 이를 보증하거나 지원하지 않습니다.
- **`LICENSE` 파일은 그대로**: 복사하거나 고쳐서 배포할 때는 `LICENSE` 파일을 지우거나 바꾸지 말고 그대로 함께 넣어 주세요.
- **이름 사용**: "콘티룸", "ContiRoom" 이름으로 수정본을 배포하거나 판매할 때는 원작자가 만들었거나 보증하는 것처럼 보이게 하면 안 됩니다. 수정본임을 밝혀 주세요.
- **만든 결과물**: 이 확장으로 만든 3D 모델과 이미지에 대한 권리와 책임은 만든 사용자에게 있습니다. AI 서비스(ChatGPT, Claude)의 이용 약관은 각 서비스에서 확인하세요.

### License and liability (English)

Copyright (c) 2026 SchP. Released under the MIT License. The software is provided "as is", without warranty of any kind. The original author is not liable for any claim or damage arising from its use, modification, or redistribution. Anyone who modifies, redistributes, or sells this software or a derivative is solely responsible for that product and for any resulting claims. Copies and derivatives must keep the original copyright notice and the license text. Do not imply that modified or resold versions are made or endorsed by the original author.

## 빌드

```bash
zip -r contiroom.rbz contiroom.rb contiroom
```

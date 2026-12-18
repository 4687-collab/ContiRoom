# ContiRoom (콘티룸)

[한국어](README.md) | **English** | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md)

Webtoon backgrounds made by talking. Chat-to-scene modeling for SketchUp.

ContiRoom is a SketchUp extension that opens a chat panel inside SketchUp. You describe a scene in plain words, and an AI (Claude Code or Codex) builds it directly in the model you have open.

> The chat panel is available in Korean and English: open `설정` (Settings) and set `언어 / Language` to English. The user guide is currently in Korean only.

## Requirements

- SketchUp 2019 or later (Windows / macOS)
- One of the following (subscription or API fees are separate)
  - Claude Code installed, and logged in by running `claude` once in a terminal
  - Codex CLI installed, and logged in with your ChatGPT account via `codex login`

## Install

1. SketchUp → Extension Manager → Install Extension → choose `contiroom.rbz`
2. Menu Extensions → 콘티룸 (ContiRoom)

## Usage

- When the chat panel opens, the AI asks what you want to build. Press a starter button (studio apartment, classroom, and so on) or describe it yourself. If the request is vague, the AI asks a few questions first. At the end of each answer it suggests next steps as buttons.
- Select an object and say something like "make this bigger".
- Attach reference images with the `Image` button or by pasting.
- Each AI tool call is one undo step (Ctrl+Z).

### Features for webtoon work

| Feature | How to use |
| --- | --- |
| Project settings | `Settings` → `New project`. Set country, era, mood, detail level, default cut ratio, line weight, and a style sheet once. Every background in that project follows them without asking again |
| Save a cut | "Save a cut looking up at the door from the bed" / "Suggest cut angles" → sets the camera and saves it as a Scene |
| Cut ratio | `Cut ratio` list → a frame of that ratio appears in the view and applies to saving and exporting |
| Export cuts | `Export cuts` list → choose the image size (long side, 800–6000 px). Each cut is exported as two line layers (hidden line, profile) and three color layers (flat color, texture, shadow), as separate PNGs or as one layered PSD (in a `filename_컷` folder next to the model file) |
| Figure dummy | `Figure dummy` list → a 170 cm mannequin, standing / sitting / lying |
| Movable parts | Doors, drawers, lights, screens, curtains and blinds are built so they can open, close, and switch on or off. Say "open the door" or "draw back the curtains", or press `Open / Switch` and click the part in the view. The state is remembered per cut |
| Swappable states | Change clock hands ("set the wall clock to 3:20"), the view outside the window (season, weather), and bedding and props (tidy / messy) by asking |
| Finishing check | After modeling, reversed faces are fixed automatically and overlapping faces are found and repaired |
| Time of day | `Time of day` list → morning, noon, afternoon, sunset, night |
| Prop library | Select an object and press `Save prop`. In another scene, say "place the wooden desk" |
| Variants | "Make a messy version of this room too" → the original is kept, and versions are split using tags and scenes |
| Match a storyboard | Attach a storyboard image and say "set up this composition" |
| Model cleanup | "The file is heavy, clean it up" → removes unused items and lists heavy components |
| Auto backup | For saved files, a copy is written to a `filename_백업` folder before the AI changes anything (once every 10 minutes, latest 10 kept) |
| Resume chat | Chats are stored per model file, so they continue the next time you open that file (saved files only) |
| Double check | Turn on `Double check` in Settings and the AI reviews and fixes its own result two more times (uses more quota) |
| Theme | In Settings: light (default) / dark / follow system |
| Language | In Settings: 한국어 / English. In English, the panel and the AI's replies are in English |

In Settings you can also change the AI type (Claude Code / Codex), the executable path, and the model. The default is Claude Code. Changing the AI type or the project starts a new chat.

Project settings, props, and chat history are stored in `%APPDATA%/ContiRoom` (Mac: `~/Library/Application Support/ContiRoom`).

## Structure

| File | Role |
| --- | --- |
| `contiroom/main.rb` | Menu, chat panel (HtmlDialog), timer loop |
| `contiroom/mcp_server.rb` | Local MCP server running inside SketchUp (127.0.0.1, random port, new token each run) |
| `contiroom/tools.rb` | The 19 tools given to the AI, and its working guide |
| `contiroom/movable.rb` | Movable parts (hinge, slide, switch, stretch, swap) and the click tool |
| `contiroom/i18n.rb` | English translations of the panel messages |
| `contiroom/studio.rb` | Cut saving and export, figure dummy, time of day, prop library, cleanup, project storage |
| `contiroom/agent.rb` | Runs `claude -p` or `codex exec` headless and reads the output |
| `contiroom/ui/chat.html` | Chat UI |

## Cautions

- This is an early version. Most features are not fully verified and errors may occur.
- Ruby code written by the AI runs directly inside SketchUp. Save important files before you start and work on a copy.
- The software is provided as is. Any damage from using it (corrupted model files, AI usage fees, and so on) is the user's responsibility.
- SketchUp, ChatGPT, Codex, and Claude are trademarks of their respective owners. This project is not affiliated with them.

First-time users: open `콘티룸_가이드.html` (the Korean user guide) in a browser and follow it.

## Changes

- **0.7.2**: Fixed a stream of `JSON::GeneratorError: source sequence is illegal/malformed utf-8` errors in the chat window. Malformed characters in AI replies or tool results are now filtered out and the work continues
- **0.7.1**: Fixed missing side outlines of curved surfaces (cylinders, bottles, rounded corners) in the exported hidden-line layer

## License and liability

Copyright (c) 2026 SchP

This project is released under the [MIT License](LICENSE). Anyone may use, modify, and redistribute it free of charge.

- **No warranty**: The software is provided "as is". The original author is not liable for any damage arising from its use, modification, or distribution.
- **Modified and redistributed versions are the responsibility of whoever makes them**: If you modify this code, combine it with something else, redistribute it, or sell it, you are responsible for that product and for every issue arising from it (including copyright, trademarks, consumer disputes, refunds, and customer support). The original author has no relationship with such modified versions or commercial products and does not endorse or support them.
- **Keep the `LICENSE` file**: When you copy or modify and distribute this project, include the `LICENSE` file as it is. Do not remove or change it.
- **Use of the name**: When distributing or selling a modified version under the name "콘티룸" or "ContiRoom", do not make it look as if the original author made or endorses it. State clearly that it is a modified version.
- **What you make**: Rights and responsibility for the 3D models and images made with this extension belong to the user who made them. For the AI services (ChatGPT, Claude), check the terms of use of each service and platform.

## Build

```bash
zip -r contiroom.rbz contiroom.rb contiroom
```

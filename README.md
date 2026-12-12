[![GitHub license](https://img.shields.io/github/license/amebalabs/TRex.svg)](https://github.com/amebalabs/TRex/blob/master/LICENSE)
[![Latest Release](https://img.shields.io/github/v/release/amebalabs/TRex)](https://github.com/amebalabs/TRex/releases/latest)
[![Github all releases](https://img.shields.io/github/downloads/amebalabs/TRex/total.svg)](https://github.com/amebalabs/TRex/releases/)


<p align="center">
 <img width="155" height="150" alt="TRex Logo" src="Resources/logo.png">
</p>

# TRex 🦖

TRex captures any text right into your Clipboard with magic of OCR. 

But what is OCR anyway? Imagine you have a PDF file or a Web page where you can't select the text, image with text on it, or even a YouTube video. Forget retyping it manually; with TRex, you can extract text from anywhere, and it is as easy as taking a screenshot.

TRex lives in the menu bar and available right where you need it the most:

![TRex](Resources/screenshot.png)

To use TRex:
1. Invoke "Capture" either through the menu bar or with a global configurable shortcut
2. Select an area of the screen you want to extract text from, just like taking a screenshot
3. There is no third step - **extracted text is in your clipboard**

Demo:

![Demo](Resources/demo.gif)

Please note, text editing application on the right is not part of TRex, this is [Tot](https://tot.rocks). 
TRex is designed to be invisible and doesn't have any UI beyond the menu bar app and preferences. 

## Use cases
TRex can help you to copy text from:
- A PDF with non-selectable text
- A screenshot
- YouTube video
- Zoom call screen sharing
- ... and more!

If you can see it on your screen - TRex can copy it.

## How to get TRex
### App Store
Buy TRex from the [App Store](https://apps.apple.com/us/app/trex-easy-ocr/id1554515538)

### GitHub
Download from [GitHub Releases](https://github.com/amebalabs/TRex/releases/latest)

### Homebrew
Install from Homebrew

```
brew install --cask trex
```

Requires macOS Sonoma (14.0) or later.

## Features

Recognition runs on your Mac unless you turn on LLM OCR: Apple Vision needs no downloads, and Tesseract runs offline once its language data is installed. LLM post-processing, when enabled, also sends text to the configured provider.

- Text recognition (OCR)
- Read QR Codes and barcodes
- Handy macOS menu bar app, with option to hide it
- Configurable global shortcuts
- Configurable recognition language
- Custom words list
- CLI tool `/Applications/TRex.app/Contents/MacOS/cli/trex`
- Automation actions
  - Run a Shortcut from Shortcuts.app
  - Open URLs found in QR codes
  - Detect and open URLs found in captured text
  - Trigger a user defined URL scheme (for integration with other apps)
- URL scheme support 
  - `trex://capture` trigger capture from screen
  - `trex://captureclipboard` trigger capture from clipboard
  - `trex://captureautomation` trigger screen capture and run automation
  - `trex://captureclipboardautomation` trigger capture from clipboard and run automation
  - `trex://shortcut?name=` set Shortcut assigned to "Run Shortcut" automation action
  - `trex://showPreferences` open app preferences

## OCR engines

TRex ships with Apple's built-in Vision OCR and uses it by default, so a fresh install needs no configuration. The other two engines are opt-in.

| Engine | When it runs | Notes |
| --- | --- | --- |
| **Apple Vision** | **Default** | On-device, no setup. Recognizes the languages macOS supports for your version of macOS. |
| **Tesseract** | Opt-in: Settings → Tesseract OCR | 100+ languages. With at least one language configured it handles **every** capture, not just the languages Apple Vision lacks. LLM OCR takes precedence when both are on. |
| **LLM OCR** | Opt-in: Settings → AI → LLM OCR Engine | Sends the capture to OpenAI, Anthropic, Ollama or a custom endpoint. Can fall back to Apple Vision when the model fails or times out. |

To use **Apple Vision only**, leave Tesseract OCR and LLM OCR off. There is no separate engine picker; the engine follows those two toggles. The recognition language, including automatic detection, is set in Settings → General and applies to Apple Vision. While LLM OCR is enabled it takes every capture and recognizes every language itself, so those language settings then only affect the Apple Vision fallback (if "fall back to built-in OCR" is enabled). LLM post-processing is independent of the OCR engine, so it can stay enabled while Apple Vision performs the recognition.

## Integrations

### Alfred

[Download official workflow](https://github.com/amebalabs/TRex/raw/main/Resources/TRex.alfredworkflow)

![Alfred](Resources/alfred.png)

### Raycast

[Download the TRex repository as a ZIP](https://github.com/amebalabs/TRex/archive/refs/heads/main.zip), then:

1. Unzip the download.
2. Open **Raycast Settings → Script Commands**.
3. Click **Add Script Directory** and select `Resources/Raycast/TRex Commands` from the unzipped folder.
4. Search Raycast for “Capture Text” to run or assign shortcuts to the TRex commands.

You can also [browse the command files](https://github.com/amebalabs/TRex/tree/main/Resources/Raycast/TRex%20Commands) or read [Raycast's Script Commands guide](https://manual.raycast.com/script-commands).

![Raycast](Resources/raycast.png)

## Acknowledgements 

Portions of this software utilize the following copyrighted material, the use of which is hereby acknowledged:
 - LaunchAtLogin - Copyright (c) Sindre Sorhus <sindresorhus@gmail.com> (sindresorhus.com)
 - KeyboardShortcuts  - Copyright (c) Sindre Sorhus <sindresorhus@gmail.com> (sindresorhus.com)

## More Apps

If you enjoy TRex you may like these as well:
* [SwiftBar](https://github.com/swiftbar/SwiftBar) - Powerful macOS menu bar customization tool
* [Esse](https://github.com/amebalabs/Esse) - Swiss army knife of text transformation for iOS and macOS

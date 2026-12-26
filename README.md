<div align="center">

<img src="docs/images/icon.png" width="128" alt="Media Organizer app icon">

# Media Organizer

Gives messy files clear names by reading what's inside them.

**[Download for Mac](https://github.com/Thyfwx/Media-Organizer-Mac/releases/latest)** &nbsp;·&nbsp; [Privacy](#privacy) &nbsp;·&nbsp; [Will it run?](#will-it-run-on-my-mac) &nbsp;·&nbsp; [Changelog](CHANGELOG.md) &nbsp;·&nbsp; [Report a problem](https://github.com/Thyfwx/Media-Organizer-Mac/issues/new/choose)

1.2.1 Alpha &nbsp;·&nbsp; macOS 26.4 or later &nbsp;·&nbsp; Free, MIT license

<img src="docs/images/review.png" width="820" alt="The review screen, showing four files with their old names and the new names the app suggests">

</div>

## How it works

1. Drop in files or folders, or press Choose Files.
2. The app reads each file and suggests a name.
3. You check the names, edit or skip any you like, and press Apply. Nothing is renamed before that.

Changed your mind? Until you quit the app, Undo Last Rename puts the old names, folders and Finder tags back.

This is an alpha, so try it on copies of your files first.

## Privacy

With Apple Intelligence, the default, your files never leave your Mac. There are no analytics, no tracking and no account.

<img src="docs/images/privacy.png" width="420" align="right" alt="The AI Engine settings, with a Data and Privacy card that says nothing leaves your Mac with Apple Intelligence">

**What an engine gets**

- The file name.
- Up to 2,500 characters of details: text found in the file, what a picture or video shows, camera model, picture size, dates, length, and tags such as title, artist, author and description.
- Today's date, your naming style, and any special instructions you typed in Settings.

**What an engine never gets**

- The photo, video or audio itself.
- The GPS location saved in a photo or video.

A place can still come through if it's written in the file name, in a tag such as the title or description, or in text the app can see. That includes the JSON info files that come with a Google Photos export, because the app reads them as text.

**When the app goes online**

- When you press Check for Updates, it asks GitHub for the latest version. If you then press Download, it gets the new version from GitHub.
- When you pick Ollama, LM Studio or Cloud, it talks to that engine.

**What stays on your Mac**

- API keys are kept in your Keychain.
- The rename history is forgotten when you quit.
- When it writes tags into a song or video, it keeps a backup copy first so you can undo. If it can't save that copy, it leaves the file alone. Those copies are cleared the next time you open the app or apply new names.

The AI Engine tab in Settings says what is sent for the engine you picked. Report a Problem opens a GitHub page, and nothing is posted unless you submit it.

<br clear="right">

## Pick your engine

| Engine | Where your file details go |
| --- | --- |
| **Apple Intelligence** (default) | Nowhere. It runs on your Mac. Without it, the app names files from keywords. |
| **Ollama** or **LM Studio** | To the model you run. If that's on another machine, the details cross your network to it. |
| **Cloud** | To the provider you choose, with your own API key. Their privacy policy applies. |

<details>
<summary>Cloud providers</summary>

OpenAI, Anthropic, Google Gemini, Groq, OpenRouter, Mistral, xAI, DeepSeek, Together AI, Fireworks AI, Cerebras, Cohere, or any OpenAI compatible address.

</details>

## Will it run on my Mac?

| | What you need |
| --- | --- |
| **Media Organizer** | A Mac with Apple silicon (an Apple chip, such as M1) on macOS 26.4 or later. Intel Macs aren't supported. |
| **Apple Intelligence** (optional) | A Mac with M1 or later, or a MacBook Neo, with Apple Intelligence turned on. On macOS 27, it can use up to 8 GB of space, or up to 14 GB on a Mac with M3 or later and at least 12 GB of memory. |
| **Ollama** or **LM Studio** (optional) | One of those apps and a model you've downloaded. Bigger models need more memory. |
| **Cloud** (optional) | An internet connection and your own API key. The provider may charge you. |

Apple's requirements are as of December 2026. Your Mac and Siri need to use the same supported language, and some features depend on your region. Check [Apple's current list](https://support.apple.com/en-us/121115).

**What Apple Intelligence does here:** it reads the details the app found in a file and suggests a name and a category. Without it, the app still works and names files from keywords.

**How heavy is it?** The model is part of macOS, so the app doesn't download one. It's used only while your files are being named, one file at a time. The first file can take longer while the model loads, and older Macs may be slower.

## What it reads

| Files | What it looks at |
| --- | --- |
| PDF | Text from the first ten pages |
| `txt` `md` `csv` `json` | The start of the file |
| `png` `jpg` `jpeg` `heic` `tiff` `gif` | Text in the picture, what it shows, camera model and date |
| `mp4` `mov` `m4v` | Length, tags, and three frames checked on your Mac |
| `m4a` `mp3` `wav` | Length and music tags |

Other plain text files, such as logs and source code, are read from the start too. For anything else, the app has only the file name to go on.

## More it can do

- Six naming styles, including date first, category first, lowercase with hyphens, and Artist - Title - Album.
- Sort files into category folders, or leave them where they are.
- Add Finder tags, which you can turn off.
- Spot exact copies so you can skip them.
- Keep names from clashing by adding (1), (2) and so on. Nothing is overwritten.

## Install

1. Download `Media-Organizer-v1.2.1.dmg` from the [latest release](https://github.com/Thyfwx/Media-Organizer-Mac/releases/latest).
2. Open the DMG and drag Media Organizer onto Applications.
3. Open Media Organizer. macOS will say it can't verify the app, because it isn't signed with a paid Apple certificate yet. Click Done.
4. Open System Settings, go to Privacy & Security, scroll down, and click Open Anyway next to Media Organizer. Confirm with your password.
5. It opens normally from then on.

Updating: drag the new app into Applications and pick Replace. Your settings stay.

## Build it yourself

Open `Media Organizer.xcodeproj` in Xcode, or run:

```sh
xcodebuild -project "Media Organizer.xcodeproj" -scheme "Media Organizer" -configuration Debug build
```

Without an Apple developer certificate for the project's team, that fails with a signing error. Build ad hoc signed instead:

```sh
xcodebuild -project "Media Organizer.xcodeproj" -scheme "Media Organizer" -configuration Debug CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build
```

There's no `Package.swift`, so `swift build` won't work. The repo has no automated tests yet. `Scripts/make_dmg.sh` makes a local release DMG.

## License

MIT, see [LICENSE.md](LICENSE.md). Made by [thyfwxit.com](https://thyfwxit.com).

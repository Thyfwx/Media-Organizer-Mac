# Media Organizer

Media Organizer is a macOS app that renames messy files by reading what's inside them, so `IMG_4921_final_v2.pdf` becomes something like `Amazon Receipt - 2026-04-11.pdf`.

Current version: 1.2.0 Alpha. It's still an alpha, so try it on copies of your files first.

## What it does

You drop files in (or press Choose Files), the app proposes a new name for each one, and you approve the changes on a review screen before anything is touched. It reads:

- PDFs: the text of the first ten pages.
- Text files (`txt`, `md`, `csv`, `json`): the start of the file.
- Images (`png`, `jpg`, `jpeg`, `heic`, `tiff`, `gif`): text found in the picture, what the picture shows, and camera and capture date from its EXIF data.
- Audio and video (`mp4`, `mov`, `m4v`, `m4a`, `mp3`, `wav`): duration and the tags already in the file. For video, three frames are checked on your Mac for text and what they show; only those labels and words go to the engine, never a frame. For `mp4`, `m4a` and `mov` files it can write artist, title and album back into the file.

## What's new in 1.2.0

- New app icon, and the Dock picture follows the time of day (you can turn this off in Settings).
- Review screen before anything changes: untick a file to skip it, click a name to edit it, click a thumbnail to preview it.
- Undo Last Rename puts names, folders and Finder tags back.
- Better names: steadier wording, no filler words, songs named Artist - Title - Album from their tags.
- Exact copies are spotted and get the same name without a second AI pass.
- Choose Files button and File > Choose Files (Cmd O). It remembers the last folder.
- Stop button and "Analyzing 3 of 12" progress while it works.
- Cleaner main window, real Finder file icons, and a short summary of what Apply will do.
- Help > Report a Problem opens a GitHub issue with your app and macOS versions filled in.
- Check for Updates handles newer version numbers correctly.

Fixes in 1.2.0:

- Folder scans no longer rename files inside app bundles.
- Files without an extension no longer get a trailing dot.
- Video files keep their recording date and title.
- Uppercase extensions are kept as they were.
- The same file can't be queued twice.

## Other things it does

- Renames in place by default. An option sorts files into category folders instead.
- Naming rules: descriptive, concise, date prefix, category prefix, lowercase with hyphens, or music (Artist - Title - Album).
- Adds the category as a Finder tag, which you can turn off in Settings.
- Adds `(2)`, `(3)` and so on when a new name is already taken, so nothing is overwritten.
- Keeps a history of what it renamed.

## Choosing an engine

Settings has four engine choices.

| Engine | Where your data goes |
| --- | --- |
| Apple Intelligence | Runs on your Mac, no setup. On a Mac without it, the app falls back to keyword naming. |
| Ollama | A model you run on your own Mac (`localhost:11434` by default). If you point it at a server elsewhere, a short excerpt of each file goes over your network to that server. |
| LM Studio | A model you run in LM Studio (`localhost:1234` by default). The same applies if you point it at another machine. |
| Cloud | Your own API key with OpenAI, Anthropic, Google Gemini, Groq, OpenRouter, Mistral, xAI, DeepSeek, Together AI, Fireworks AI, Cerebras, Cohere, or any OpenAI compatible address. A short excerpt of each file goes to that provider. |

## Privacy

No analytics, no tracking, no account. Apart from the engine you pick, the app only goes online when you press Check for Updates. Report a Problem opens a GitHub page in your browser, and nothing is posted unless you submit it.

## Install

1. Download `Media-Organizer-v1.2.0.dmg` from the [latest release](https://github.com/Thyfwx/Media-Organizer-Mac/releases/latest).
2. Open the DMG and drag Media Organizer onto Applications.
3. Open Media Organizer. macOS will say it can't verify the app, because it isn't signed with a paid Apple certificate yet. Click Done.
4. Open System Settings, go to Privacy & Security, scroll down, and click Open Anyway next to Media Organizer. Confirm with your password.
5. It opens normally from then on.

Updating from 1.1.1: drag the new app into Applications and pick Replace. Your settings stay.

Needs macOS 26.4 or later.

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

## Limits

- Only the file types listed above are read for content. Anything else gets no content to work from.
- With the Cloud engine, a short excerpt of each file leaves your Mac. Use Apple Intelligence, or Ollama or LM Studio on your own Mac, if that matters.
- The app isn't notarized yet, so the first open needs Open Anyway as described above.

## License

MIT, see [LICENSE.md](LICENSE.md).

Site: [thyfwxit.com](https://thyfwxit.com)

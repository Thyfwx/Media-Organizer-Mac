# Changelog

## 1.2.1 Alpha

- **Privacy fix:** videos can carry the place they were recorded, and earlier versions included that tag in the details given to the engine. With Apple Intelligence it stayed on your Mac. With a cloud provider, or an Ollama or LM Studio server on another machine, it was sent there. The app now uses only a short list of tags, such as title, artist, date and camera model, and skips the saved location. The same goes for audio files.
- **Safer tag writing:** when the app writes tags into a song or video, it now saves the undo copy first. If that copy can't be saved, the file is left as it was and you're told why.
- **Safer renaming:** writing tags never replaces a file that shows up with the same name partway through, a locked song or video is left alone, and an Undo that fails keeps the saved original so you can try again.

## 1.2.0 Alpha (2026-12-19)

New engines, a clearer Settings screen, and videos that are actually looked at. Released as v1.2.0-alpha.

- **Cloud providers:** OpenAI, Anthropic, Google Gemini, Groq, OpenRouter, Mistral, xAI (Grok), DeepSeek, Together AI, Fireworks AI, Cerebras, Cohere, and a Custom option for any server that speaks the OpenAI format (Perplexity, Azure, your own).
- **Cost safety:** every naming request is capped at 600 output tokens (1500 for OpenAI and Gemini, which count hidden thinking inside the same limit). Test connection is capped at 128 tokens. Loading a model list is free. A reply that can't be parsed is retried once; a failed request (bad key, no network, declined file) is never retried. The default model for each provider is its small, fast, low cost family.
- **Videos:** three frames per video (mp4, mov, m4v) are analyzed on your Mac with the same text and scene detection photos get, so a video can be named for what it shows. Only the resulting labels and text go to an engine, never a frame.
- **Naming rules:** the Renaming Rule now holds for every engine, because the app applies it after the engine answers instead of hoping the model obeys.
- **Glass follows your Mac.** Surfaces use the system's own Liquid Glass, so they follow System Settings, Appearance (Clear or Tinted) and Reduce Transparency with no setting in the app. The drop zone disc, engine badge, banners, review rows and settings cards all use it.
- **Resizing is smooth.** The aurora background lives in a fixed-size world that the window reveals, so dragging the window edge no longer re-shuffles the blobs and particles. Measured: 27 average pixel change after resizing out and back before, 0 after.
- **Apple Intelligence on the AI Engine tab:** the logo, a readiness status, and a Data and privacy card that says exactly what leaves your Mac for each engine.
- **Anthropic fix:** the model list now loads (the filter wrongly discarded every Anthropic model), and Claude models that put a "thinking" block before the answer are read correctly. Models also load a moment after you paste a key, with no need to press Return, and the model name can be typed when no list comes back.
- **Prompt fixes:** the naming prompt's examples are now valid JSON with invented names, which stopped Apple Intelligence copying semicolons (a quarter of files fell back) and copying a real band name into an unrelated recording. A rule keeps section headers like MEDIA METADATA out of names.
- **Better keyword fallback for documents:** PDFs, text and CSV are named from their first words, and a brand word inside a paragraph (a resume that mentioned Tesla) no longer renames the file.
- **App icon:** the same pink glass card design with a night picture (moon, stars, three peaks of different sizes, a lake that reflects them) and five pastel dots. The back card is see-through pink glass, and the plate is white in light mode and dark in dark mode.
- **A Dock icon that follows your day:** the sun and moon sit where they really are in the sky for your time zone, the sky changes through dawn, day, dusk and night, the moon shows its real phase (flipped in the southern hemisphere), and the lake is a soft rippled reflection made with Core Image. It updates every 15 minutes and when the Mac switches between light and dark. Settings, General, Appearance can turn it off and pick a moon style. It uses the time zone's main city, with no internet and no location permission.
- **Sounds and notifications:** Settings, General has a sound menu with the standard macOS sounds and a Send test notification button.
- **Liquid Glass buttons:** Analyze, Apply All Changes and Cancel All use the system's glass button styles, and the engine badge updates as soon as you change engine.
- **Honest failures:** if Apple Intelligence declines a file or can't be used, the file gets keyword naming and the banner says why, including the start of an unusable reply.
- **Settings text:** Smart Naming and Appearance explain what each control does.

## 1.1.2 and earlier changes

Changes since the v1.1.1 release.

## Fixed

- **Apple Intelligence names were being thrown away.** The naming prompt never listed the JSON keys the app needs, so the model's replies failed to decode and every file silently kept its original name. The prompt now states the exact keys, and when a reply still can't be read, the app falls back to keyword matching instead of giving up.
- **Finder tags were never written.** Tagging failed with error -43 and was counted as a failed rename. Tags are now written correctly, merged with any tags the file already has (including on renamed audio and video), and the model's keywords are applied along with the category.
- **Errors were invisible.** Analysis and rename errors were stored but never shown. A dismissible banner now appears on the main screen.
- **Apply could run twice.** Apply All and Cancel All are disabled while changes are being applied.
- **Media export could lose a file.** The destination was deleted before the new file was moved in. It is now swapped in atomically, and `.mov` files are exported as `.mov` instead of `.mp4`. A failed export no longer leaves a temp file behind.
- **Keyword matching used substrings.** "mater" matched "material". Matching is now whole word.
- **Basic (no AI) mode ignored your naming rule and most of the file's text.** It now applies the date prefix, category prefix, concise and SEO rules, and reads the full content snippet instead of one line.
- **Update check.** Versions compare as numbers (1.10.0 is newer than 1.9.0), the download link comes from the release's real DMG asset, HTTP errors are reported, and a failed download no longer leaves the button stuck.
- **Two crash guards.** Model output with reversed braces, and a media duration that isn't a finite number.
- **Sound and notification settings did nothing.** They now play a sound and post a notification when a batch finishes, and the notification shows as a banner even while the app is in front.
- **The close button on the review screen could discard a batch mid-apply.** It is disabled while changes are being applied.
- **The drop zone never lit up while dragging files over it.** It now tints and scales as intended.
- **Old Finder tags could be lost on exported media** when "Tag files" was turned off. They are always restored.
- **An empty name from the AI** now falls back to keyword matching instead of being accepted.
- **Update install** is disabled when a release has no DMG, and the download shows a plain "Downloading..." indicator instead of a progress bar stuck at zero.
- **Review screen rows** use a frosted material that reads in both light and dark mode.

## Added

- **Engines.** Settings, AI Engine now offers Apple Intelligence, Ollama, LM Studio and Cloud (OpenAI, Anthropic, Google Gemini, Groq).
  - Ollama and LM Studio: set the server address, then pick a model from the list the server reports.
  - Cloud: pick a provider, paste your API key (stored in the Keychain, not in preferences), then pick a model from the provider's own list.
  - A Test connection button sends one tiny request through the same path naming uses.
  - If an engine can't answer, the file is named from keywords found in it, and the app says so after the batch.
  - The engine badge in the main window shows which engine is active.

## Changed

- **AI Engine settings.** The tab shows live status for Apple Intelligence, and the old Pro Local placeholder and unused cloud code are gone.
- **Apple Intelligence logo** on the engine badge and the settings card, in the system gradient. It pulses while files are analyzed.
- **Liquid Glass.** The drop zone disc is now a real Liquid Glass surface that reacts to the pointer and tints while you drag files over it.
- **Background styles.** Settings, General, Appearance: Aurora (animated), Glass, or Solid. Aurora pauses when Reduce Motion is on or the window is in the background.
- **Settings layout.** Cards line up at the same width, and the instructions box matches the card in light mode.
- **One version number.** The About panel and Settings read the project's version instead of each carrying their own copy.

## Known gaps

- The Ollama and LM Studio engines were tested against a mock server that speaks their API, not a real model, and the Cloud engine has not been tried with a real API key.
- Apple Intelligence replies still vary: some files fall back to keyword naming.
- The Settings and review screens were checked in light and dark mode, but not every combination of background style and mode.

# Archive downloads (experimental)

Open Sparkle Settings → Stories → Download All Archive. Select Stories Archive or Archived Posts. Grant Photos access. The feature reads the current account's archive and queues available photos/videos, including carousel slides, directly to Photos. Keep Instagram open until the scan ends. See Downloads for save results, retry, and cancellation. Stop scanning leaves previously queued jobs intact.

The scanner uses the existing authenticated Instagram API wrapper, performs sequential requests, checks account identity throughout, skips recognized duplicates, and stops rather than retrying rate limits or account challenges. It does not modify your Instagram archive. Media URLs are limited to HTTPS Instagram/Meta CDN hosts. Original post dates are used as Photos creation dates when available.

Sparkle 1.7.5 targets Instagram 460.0.0. Download history is copied and saved off the main thread, and Photos duplicate records are written in batches so a large archive scan does not stall Instagram while it leaves the foreground. Stories Archive pagination uses the same `archive/reel/day_shells_paginated/` request Instagram's `IGMediaShellGalleryController` uses, then loads day media through Instagram 460's signed `feed/reels_media_stream/` POST and falls back to `feed/reels_media/` with the same archive reel ids. Archived Posts continue to use `feed/only_me_feed/`. The scanner keeps at most 24 archive downloads in flight and submits them in small jobs so a large archive does not stall the phone. Stop scanning ends discovery; downloads already queued keep going. Starting again, including Retry, rescans from the beginning and skips media already saved to Photos or already queued. Copy Diagnostics records sanitized payload field names and types, HTTP status, response error details and pagination only. Highest-resolution direct video/image candidates are used; separate DASH tracks, unavailable media and original pre-upload files are not guaranteed. The existing Photos duplicate ledger has a finite capacity. An archive scan finishing means discovery completed, not that every queued save succeeded.

## Validation checklist

- On macOS, run `tests/run-archive-tests.sh` to exercise parser, owner validation, pagination and video/carousel handling.
- Run `python3 tools/lint-i18n.py`.
- Build Sparkle with the existing Theos workflow or source build instructions; use a clean authorized Instagram 457.0.0 IPA, not an already injected Sparkle IPA.
- On a test installation, grant Photos access, scan a small archive with multiple days, and compare dates, counts and video playback with Instagram. Repeat for archived posts including a carousel.
- Re-run the same scan and verify recognized duplicates are skipped. Test no-login, denied Photos access, network failures, account switching, stop scanning, and a large archive with pagination.
- Only replace an existing signed app after testing and verifying its original bundle identifier and signing entitlements.

## Local macOS build (Instagram 460 test)

If GitHub cancels the job without assigning a hosted runner, use a Mac instead. Download your authorized, clean 460 IPA to the Mac first. The temporary source link may expire; this builder accepts a local file and never uploads it. Full Xcode with its iOS platform, Homebrew, internet access and sufficient free disk space are required.

```sh
git clone -b feature/archive-download https://github.com/anoosh1/sparkle-ig.git sparkle-archive
cd sparkle-archive
bash tools/build-archive-local.sh ~/Downloads/Instagram460.ipa
```

Replace the file path with the actual downloaded IPA. The script creates an independent build tree under your home folder, checks the IPA's version and bundle ID, runs the native parser tests, installs build dependencies, builds FFmpeg and packages the tweak. It leaves the original IPA and existing Theos installation untouched. It prints the unsigned IPA path on success. Optional app extensions are stripped, and stock app icons are retained on older Xcode. Native parser tests, tweak compilation and unsigned Instagram 460 packaging succeeded on macOS with Xcode 27.2. On-device compatibility with Instagram 460 remains to be verified. Do not overwrite your installed app until you have validated signing and a successful launch. Keep the IPA private; do not upload it to a public repository or release.

# Archive downloads (experimental)

Open Sparkle Settings → Stories → Download All Archive. Select Stories Archive or Archived Posts. Grant Photos access. The feature reads the current account's archive and queues available photos/videos, including carousel slides, directly to Photos. Keep Instagram open until the scan ends. See Downloads for save results, retry, and cancellation. Stop scanning leaves previously queued jobs intact.

The scanner uses the existing authenticated Instagram API wrapper, performs sequential requests, checks account identity throughout, skips recognized duplicates, and stops rather than retrying rate limits or account challenges. It does not modify your Instagram archive. Media URLs are limited to HTTPS Instagram/Meta CDN hosts. Original post dates are used as Photos creation dates when available.

This is an experimental implementation for Sparkle 1.7.0 / Instagram 457.0.0: the undocumented archive response shape and endpoint availability must be checked on-device. Highest-resolution direct video/image candidates are used; separate DASH tracks, unavailable media and original pre-upload files are not guaranteed. The existing Photos duplicate ledger has a finite capacity. An archive scan finishing means discovery completed, not that every queued save succeeded.

## Validation checklist

- On macOS, run `tests/run-archive-tests.sh` to exercise parser, owner validation, pagination and video/carousel handling.
- Run `python3 tools/lint-i18n.py`.
- Build Sparkle with the existing Theos workflow or source build instructions; use a clean authorized Instagram 457.0.0 IPA, not an already injected Sparkle IPA.
- On a test installation, grant Photos access, scan a small archive with multiple days, and compare dates, counts and video playback with Instagram. Repeat for archived posts including a carousel.
- Re-run the same scan and verify recognized duplicates are skipped. Test no-login, denied Photos access, network failures, account switching, stop scanning, and a large archive with pagination.
- Only replace an existing signed app after testing and verifying its original bundle identifier and signing entitlements.

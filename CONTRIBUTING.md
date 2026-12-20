# Contributing

Open an issue for reproducible bugs or feature ideas. Include the macOS version, language, expected behavior and a small example with dummy data. Report sensitive issues [privately](SECURITY.md).

For a pull request, keep changes focused, add a regression test and update both language tables when changing visible text. Run `bash Scripts/check.sh` and mention any skipped tests. The system shortcut test uses a fallback if the default is taken and skips if both are busy. Use simulated input in tests and keep your own signing credentials and local Xcode settings out of commits.

If you test the real input shield, verify the unlock shortcut first and choose the one-minute timer. Check both standard and extended locking. Confirm that losing focus releases input.

Submit only material you can share under [GPL-3.0-only](LICENSE). Keep the [original branding](BRANDING.md) out of patches. The neutral art generators live in `Scripts/`.

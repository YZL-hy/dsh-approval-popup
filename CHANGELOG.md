# Changelog

## 1.1.0 - 2026-12-25

- Added a system prompt instruction asking the model to briefly explain permission requests in the conversation before the tool call.
- Styled the native WPF approval window to match the DSH approval card: warning strip, title, code block, rounded buttons, and light/dark theme support.
- Reduced font sizes and unified fonts to avoid inconsistent weight rendering.
- Moved the native window to the bottom-right corner.
- Fixed a WPF XAML parse error that caused the native window to fall back to the in-page popup.

## 1.0.0

- Initial release: Windows system-level always-on-top approval window with Windows 11 notification sound, in-page popup fallback, and multi-language approval copy.

# Changelog

## Unreleased

## 0.1.0

- Added Railtie configuration, custom client injection, parameter filtering and optional Active Support notifications.
- Added local VAT, GST and EORI validators with opt-in remote checks and typed outage propagation.
- Added raw webhook verification, isolated test helpers, RBS declarations and a runnable Rails checkout application.
- Added installed-package checks for Rails 8.0 and 8.1.
- Reject invalid injected clients, filter both signature headers and keep inconclusive responses out of registration decisions.
- Require an approved Ruby SDK archive digest when testing a RubyGems release.

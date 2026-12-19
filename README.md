# Avatcado for Rails

<img src="https://www.avatcado.com/logo-512.png" width="64" height="64" alt="" />

[![CI](https://github.com/avatcado/avatcado-rails/actions/workflows/ci.yml/badge.svg)](https://github.com/avatcado/avatcado-rails/actions/workflows/ci.yml)
[![Rails 8](https://img.shields.io/badge/Rails-8.0%20%7C%208.1-CC0000)](https://rubyonrails.org/)
[![License](https://img.shields.io/badge/license-MIT-green)](LICENSE)

Add local VAT, GST and EORI checks to Active Model and Active Record. Opt in to remote verification where a business decision requires it. A Railtie configures a reusable [Ruby SDK](https://github.com/avatcado/avatcado-ruby) client, filters sensitive parameters and supports signed webhook requests.

## Installation

This first release is a candidate. Until the RubyGems release is verified, use the [local installation instructions](CONTRIBUTING.md). Once version 0.1.0 is available, add `gem "avatcado-rails", "~> 0.1.0"` to your Gemfile and run `bundle install`. Rails loads the Railtie automatically. A project that disables automatic gem loading should `require "avatcado-rails"` before the application initializes.

| Dependency | Supported versions |
| --- | --- |
| Ruby | 3.3, 3.4 and 4.0 |
| Rails components | Railties and Active Model 8.0 or 8.1 |
| Ruby SDK | `avatcado` 0.1.x, verified against 0.1.0 |

For Rails 8.0, use `gem "json", "~> 2.9"` in your Gemfile. Its JSON renderer uses an option removed in JSON 3. Rails 8.1 works with JSON 3 in the verified consumer.

## Start with local validation

Include `Avatcado::Rails::Validations` in the model. Add `validates :vat_number, avatcado_vat: true` or `validates :eori_number, avatcado_eori: true, allow_blank: true`. These checks require no credentials and make no requests. The VAT validator also supports GST.

A locally recognized number may still be unregistered. Remote checking requires an explicit `remote: true` option. Local malformed and unsupported values stop before any API call.

| Model outcome | Meaning |
| --- | --- |
| `:malformed` | The submitted number has an invalid format. |
| `:unsupported` | The local validator does not support this country. |
| `:not_registered` | A completed, fresh lookup returned a negative answer. |
| `:review_required` | The answer was cached, stale, from a fallback source or inconclusive in a custom client. |
| `Avatcado::UnavailableError` | The registry could not answer. Defer the decision or retry later. |

Check `record.errors.of_kind?(:vat_number, :not_registered)` for a completed negative answer. Network failures, timeouts, permission failures and rate limits propagate as typed SDK exceptions. They leave the field without a registration error.

## Configure remote validation

Create `config/initializers/avatcado.rb`. Set `config = Rails.application.config.avatcado`, `config.enabled = true` and `config.api_key = Rails.application.credentials.dig(:avatcado, :api_key)`. Configure `config.webhook_secret` independently when receiving events. Use server-side test keys for synthetic lookups. Keep keys, signing secrets and customer records out of logs.

| Setting | Default and behavior |
| --- | --- |
| `enabled` | `false`. Local checks and webhook verification remain available. |
| `api_key` | No default. Required when enabled without an injected client. |
| `client` | Optional application-owned client. Overrides client construction and its HTTP settings. |
| `transport` | Optional thread-safe SDK callable for one authenticated exchange. |
| `timeout`, `total_timeout` | Ten seconds per attempt and thirty seconds for the whole call. |
| `retries`, `max_retry_delay` | Zero extra attempts and a five-second maximum retry delay. |
| `notifications` | `true`. Emit `request.avatcado` for a client constructed by the Railtie. |
| `webhook_secret` | No default. Missing secrets cause verification to fail closed. |

Initialization validates the settings and freezes them after application initializers run. `Avatcado::Rails.client` resolves the configured client. If remote access is disabled, it raises `Avatcado::Rails::DisabledError`. Inject a client per tenant with `client: ->(record) { record.account.avatcado_client }` on a remote validator. Missing tenant clients and invalid client or transport settings raise a configuration error. Exceptions from tenant and requester lookups propagate without adding a registration error. Use `Avatcado::Rails.with_client(client)` for a scoped override in the current Rails execution context.

VAT validation accepts `requester_vat_number:` as a string or a callable taking the record. A requester normally disables cache and fallback. Pass `cache:` and `fallback:` explicitly to override that policy. EORI supports `cache:` only. Use standard Rails `if:` and `on:` options to limit remote checks to deliberate workflows.

## Try a complete checkout

The [offline application](examples/checkout/app.rb) boots Rails, sends in-process requests to both endpoints and verifies a signed event. After local installation, run `ruby examples/checkout/app.rb`. It needs no account or external service. The [controller and model](examples/checkout/checkout.rb) distinguish five checkout outcomes.

```ruby
# frozen_string_literal: true

require "avatcado-rails"
require "action_controller/railtie"

class Checkout
  include ActiveModel::Model
  include Avatcado::Rails::Validations

  attr_accessor :vat_number
  validates :vat_number, avatcado_vat: { remote: true }
end

class CheckoutController < ActionController::API
  # In production, persist each verified event with a unique account-scoped
  # key before acknowledging the request. This demo keeps one account in memory.
  INBOX = {}
  LOCK = Mutex.new

  def create
    checkout = Checkout.new(vat_number: params[:vat_number])
    if checkout.valid?
      render json: { decision: "verified" }
    else
      reason = checkout.errors.details.fetch(:vat_number).first.fetch(:error)
      render json: { decision: reason }, status: reason == :review_required ? 409 : 422
    end
  rescue Avatcado::UnavailableError, Avatcado::TimeoutError, Avatcado::NetworkError,
         Avatcado::RateLimitError, Avatcado::InvalidResponseError
    render json: { decision: "retry_later" }, status: 503
  end

  def receive
    event = Avatcado::Rails.verify_webhook(request)
    LOCK.synchronize { INBOX[event.event_key] ||= event } if event.event_key
    head :no_content
  rescue Avatcado::WebhookError
    head :bad_request
  end
end
```

The receiver authenticates the original `request.raw_post` and signed timestamp before decoding JSON. Preserve all signature headers through your proxy and reject duplicated values. The SDK allows a five-minute window in either direction. A fixed `now:` and a shorter `tolerance:` support deterministic tests.

The in-memory example covers one account. In production, store the signed event key and resulting work atomically in durable storage, scoped by account. Test events have no business key. Delivery IDs are unsigned and can change on replay.

## Test and observe

Require `"avatcado/rails/testing"` and include `Avatcado::Rails::TestHelper` in your Minitest case or RSpec group. Within `with_avatcado do |mock|`, queue `mock.vat("DE000000000", :invalid)` or `mock.eori("GB111111111111", :unavailable)` before exercising the model. The helper verifies expected calls and restores the previous client even when a block raises. Use [the model tests](tests/validations_test.rb) and [request tests](tests/checkout_test.rb) as runnable examples.

Subscribe to `request.avatcado` through Active Support notifications. The payload includes method, path template, status, bounded error code, attempt number, elapsed seconds and retry decision. Avoid adding keys, IDs, query strings, raw request bodies or receiver evidence to logs and metrics. The integration adds common registration and secret fields to Rails parameter filtering, including `X-Avatcado-Signature`, `X-Vatly-Signature` and their Rack names. Add your own custom field names to `config.filter_parameters`.

## Compatibility and support

The first release has no earlier public baseline. Patch releases preserve public signatures. Additive features use minor releases. Breaking changes require migration notes and a minor release before 1.0 or a major release after 1.0. Deprecations include a replacement and remain available through at least one later minor version before removal at a breaking boundary.

Maintained by Remco de Jongh. See the [MIT license](LICENSE), [changelog](CHANGELOG.md), [contribution guide](CONTRIBUTING.md) and [security policy](SECURITY.md).

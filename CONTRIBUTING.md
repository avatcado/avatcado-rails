# Contributing to Avatcado for Rails

Use Ruby 3.3 or newer, RubyGems and Git. Public checks use only synthetic data. They need no account, live API, private repository or credentials.

## Set up the SDK

The integration tests require the exact stable Ruby SDK declared by `SDK_VERSION`. Before the first public gem release, clone the public `avatcado/avatcado-ruby` repository beside this checkout and check out the reviewed revision. Export `AVATCADO_RUBY_REVISION` with that full 40-character lowercase commit ID and leave `AVATCADO_RUBY_REGISTRY_SHA256` unset.

```sh
mkdir -p .build
bash scripts/prepare_sdk .build/ruby-sdk ../avatcado-ruby
```

After the SDK is released, unset `AVATCADO_RUBY_REVISION` and export `AVATCADO_RUBY_REGISTRY_SHA256` with the independently approved SHA-256 digest of the published `.gem` file. Use the 64 lowercase hexadecimal characters from the reviewed release record. Never derive the expected digest from the download being checked.

```sh
mkdir -p .build
bash scripts/prepare_sdk .build/ruby-sdk
```

This mode fetches the exact stable SDK from RubyGems and checks its digest before parsing or installing it. Configure exactly one of these two repository variables for CI. Both modes reject missing versions, prereleases and mismatched inputs. Use a fresh output directory for each run.

## Run locally

```sh
export RAILS_VERSION=8.1.4.1
gem install --no-document minitest:5.27.0 rbs:4.3.0
gem install --no-document "railties:$RAILS_VERSION" "activemodel:$RAILS_VERSION"
ruby scripts/test_gates.rb
ruby scripts/verify_package.rb --sdk .build/ruby-sdk/avatcado-0.1.0.gem --out .build/candidate
```

For the second supported line, repeat with `RAILS_VERSION=8.0.5.2` and install `json:2.21.2`. Use a new candidate output directory. Both lines run the Rails checkout and webhook endpoints in process, including a simulated upstream outage. The package check loads the client and integration from freshly installed gems, validates the public RBS signatures and requires every contract case to pass.

Install the verified pair in a disposable development gem environment to work on the integration or run the application directly.

```sh
gem install --local --no-document .build/ruby-sdk/avatcado-0.1.0.gem
gem install --local --no-document .build/candidate/avatcado-rails-0.1.0.gem
ruby -Ilib scripts/test.rb
ruby examples/checkout/app.rb
```

## Submit a change

Write a failing test first. Exercise local and remote behavior separately. Assert that disabled settings never submit customer data, that unavailable checks leave no negative registration error and that client overrides restore correctly. Use `with_avatcado` to isolate your tests. Keep the [shared contract](tests/fixtures/contract-v1.json) synchronized from its reviewed source. Never edit signed callbacks to make failing checks pass.

Document API changes in RBS, the README and the changelog. Include the tested Ruby and Rails versions. Remove customer identifiers and credentials from examples and reports. Use the [security policy](SECURITY.md) for private vulnerability reports.

Public CI verifies artifacts without release credentials. Release maintainers must verify the exact package and SDK digests, source revisions, protected integration results and compatibility against the previous public release. The restricted gateway accepts only an explicit HTTP loopback port and a synthetic credential. Never overwrite an existing version. Verify a fresh public installation after release and halt promotion on failure.

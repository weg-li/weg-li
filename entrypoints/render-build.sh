#!/usr/bin/env bash
# exit on error
set -o errexit

bundle install --jobs=4 --retry=3 --redownload

platform="$(uname -m)-linux"
gem install thruster --version 0.1.28 --platform "$platform" --no-document
rehash 2>/dev/null || true
bundle binstubs thruster --force

bundle check
bundle exec ruby -e 'spec = Gem::Specification.find_by_name("thruster"); executable = Gem.bin_path("thruster", "thrust"); abort "Thruster executable missing" unless executable && File.exist?(executable); puts "Thruster #{spec.version}: #{executable}"'

bundle exec rake plates:download_models

yarn install
NODE_OPTIONS=--openssl-legacy-provider bundle exec rails assets:precompile
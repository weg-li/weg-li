#!/usr/bin/env bash
set -euxo pipefail

bundle install
bundle exec rake plates:download_models

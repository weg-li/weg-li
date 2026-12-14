# frozen_string_literal: true

source "https://rubygems.org"

ruby "4.0.10"

gem "rails", "8.1.4.1"
gem "turbo-rails"
gem "connection_pool", "~> 2.3.0"

gem "json", "~> 2.21.2" # duplicate keys are rejected with an error and i did not find a way to configure this in rails
gem "bootsnap", require: false
gem "rack"
gem "openssl"
gem "propshaft"
gem "puma"
gem "cssbundling-rails"
gem "redis"
gem "hiredis"
gem "sidekiq", "~> 7.1.4"
gem "sidekiq-scheduler"
gem "time_splitter"
gem "bitfields"
gem "exifr"
gem "net-sftp"
gem "omniauth", ">= 2.0"
gem "omniauth-rails_csrf_protection", ">= 1.0"
gem "omniauth-twitter"
gem "omniauth-github", ">= 2.0"
gem "omniauth-google-oauth2"
gem "omniauth-telegram"
gem "omniauth-apple"
gem "omniauth-amazon", github: "davidtaylorhq/omniauth-amazon", branch: "omniauth-2"
gem "webauthn", "~> 3.5"
gem "slim-rails"
gem "kramdown"
gem "kaminari"
gem "kaminari-bootstrap", "~> 3.0.1"
gem "acts_as_api"
gem "pg"
gem "activerecord-postgis-adapter"
gem "scenic"
gem "rubyzip"
gem "i18n"
gem "geocoder"
gem "image_processing"
gem "google-cloud-storage"
gem "mini_magick"
gem "mini_portile2"
gem "color", "~> 1.8"
gem "prawn"
gem "prawn-markup"
gem "prawn-qrcode"
gem "prawn-emoji"
gem "administrate", "1.0.0"
gem "administrate-field-active_storage"
gem "appsignal"
gem "http"
gem "swagger-blocks"
gem "rswag-ui"
gem "strip_attributes"
gem "jsbundling-rails"
gem "utf8-cleaner"
gem "rack-cache"
gem "rack-attack"
gem "thruster"
gem "memo-it"
gem "valid_email2"
gem "paper_trail"
gem "administrate-field-paper_trail"
gem "bcrypt_pbkdf"
gem "ostruct"

# ruby 3 https://stackoverflow.com/questions/70500220/rails-7-ruby-3-1-loaderror-cannot-load-such-file-net-smtp
gem "matrix", require: false
gem "net-smtp", require: false
gem "net-imap", require: false
gem "net-pop", require: false

group :development do
  gem "listen"
  gem "letter_opener"
  gem "web-console"
  gem "dotenv-rails"
  gem "rubocop"
  gem "slim_lint"
  gem "prettier_print"
  gem "syntax_tree"
  gem "syntax_tree-haml"
  gem "syntax_tree-rbs"
  gem "ruby-lsp-rspec", require: false
end

group :development, :test do
  gem "byebug"
  gem "faker"
  gem "fabrication"
  gem "rspec-rails"
  gem "rspec-retry"
  gem "webmock"
end

gem "acts-as-taggable-on", "~> 13.0"

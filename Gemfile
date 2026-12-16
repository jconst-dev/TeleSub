source "https://rubygems.org"

ruby file: ".ruby-version"

gem "rails", "~> 8.1.4"
gem "pg", "~> 1.6"
gem "puma", ">= 7.0"
gem "bcrypt", "~> 3.1.22"
gem "pundit", "~> 2.5"
gem "prawn", "~> 2.5"
gem "prawn-table", "~> 0.2.2"
gem "csv"

gem "solid_cache"
gem "solid_queue"

gem "bootsnap", require: false
gem "tzinfo-data", platforms: %i[ windows jruby ]

group :development, :test do
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"
  gem "brakeman", require: false
  gem "bundler-audit", require: false
  gem "rubocop-rails-omakase", require: false
end

group :test do
  gem "simplecov", require: false
end

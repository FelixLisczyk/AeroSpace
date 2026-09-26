#!/usr/bin/env bash
# Builds and installs from source using the default Xcode, ensuring build
# prerequisites are available.
set -euo pipefail
cd "$(dirname "$0")"

# The system default Ruby may be newer than the Gemfile's `~> 3.0` constraint
# (used by build-docs.sh). Fall back to a Homebrew-provided Ruby 3.x if so.
if ! ruby -e 'exit(RUBY_VERSION.split(".")[0].to_i < 4)' 2>/dev/null; then
    ruby34_prefix="$(brew --prefix ruby@3.4 2>/dev/null || true)"
    if ! test -x "$ruby34_prefix/bin/gem"; then
        echo "Installing ruby@3.4 (system ruby is too new for the docs Gemfile)..."
        brew install ruby@3.4
        ruby34_prefix="$(brew --prefix ruby@3.4)"
    fi
    # Prefer this Ruby's Bundler over an older copy in Homebrew's shared site_ruby.
    export RUBYLIB="$ruby34_prefix/lib/ruby/3.4.0${RUBYLIB:+:$RUBYLIB}"
    if ! "$ruby34_prefix/bin/gem" list bundler -i --silent > /dev/null 2>&1; then
        "$ruby34_prefix/bin/gem" install bundler --no-document
    fi
    export PATH="$ruby34_prefix/bin:$PATH"
fi

if ! command -v cargo > /dev/null 2>&1 || ! command -v rustc > /dev/null 2>&1; then
    echo "Installing Rust (needed to generate shell completions)..."
    brew install rust
fi

if ! command -v fish > /dev/null 2>&1; then
    echo "Installing fish (needed to validate generated shell completions)..."
    brew install fish
fi

./build-release.sh --allow-dirty "$@"
./install-from-sources.sh --dont-rebuild

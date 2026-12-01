# The user-specific dirs (uv/local installs, ~/bin, Cargo/Rust, opencode) are
# only added for non-root users — root shouldn't run things out of a user's
# home, which under `sudo zsh` may still be the invoking user's (matches the
# .bashrc behavior on Linux). Resulting order: ~/.opencode/bin, Cargo,
# ~/.local/bin, ~/bin.
if [ "$EUID" -ne 0 ]; then
  export PATH=$HOME/.local/bin:$HOME/bin:$PATH
  # Add Cargo/Rust to PATH if installed (rustup writes ~/.cargo/env).
  [ -f "$HOME/.cargo/env" ] && source "$HOME/.cargo/env"
  export PATH=$HOME/.opencode/bin:$PATH
fi

# If a per-user Perl library exists (~/perl5, set up by local::lib / cpanm),
# load its env vars so `perl` and CPAN modules resolve from there. Cached so
# subsequent shells avoid spawning perl on startup.
if [ -d "$HOME/perl5/lib/perl5" ]; then
  _perl_cache="${XDG_CACHE_HOME:-$HOME/.cache}/perl-local-lib"
  # Regenerate when the cache is missing, empty, or older than the lib dir.
  # The output goes to a temp file first and is only moved into place when it
  # is non-empty: writing straight to the cache would leave an empty,
  # freshly-dated file if perl failed, and that file would then be sourced (and
  # never rebuilt) until the lib directory changed.
  if [ ! -s "$_perl_cache" ] || [ "$HOME/perl5/lib/perl5" -nt "$_perl_cache" ]; then
    mkdir -p "${_perl_cache%/*}"
    if perl -I"$HOME/perl5/lib/perl5" -Mlocal::lib="$HOME/perl5" > "$_perl_cache.tmp" 2>/dev/null &&
       [ -s "$_perl_cache.tmp" ]; then
      mv -f "$_perl_cache.tmp" "$_perl_cache"
    fi
    rm -f "$_perl_cache.tmp"
  fi
  [ -s "$_perl_cache" ] && source "$_perl_cache"
  unset _perl_cache
fi

# Point the linker at the active macOS SDK's lib dir so compiling/linking
# against system libraries works (xcrun resolves the current SDK path).
# xcrun is slow (often 50-200ms, more after an Xcode/CLT update), so its
# answer is cached and only re-queried once the cached SDK dir disappears.
# After switching SDKs with xcode-select, delete the cache file to refresh.
if command -v xcrun &>/dev/null; then
  _sdk_cache="${XDG_CACHE_HOME:-$HOME/.cache}/macos-sdk-path"
  _sdk=""
  [ -r "$_sdk_cache" ] && read -r _sdk < "$_sdk_cache"
  if [ -z "$_sdk" ] || [ ! -d "$_sdk" ]; then
    _sdk="$(xcrun --show-sdk-path 2>/dev/null)"
    if [ -n "$_sdk" ]; then
      mkdir -p "${_sdk_cache%/*}" && printf '%s\n' "$_sdk" > "$_sdk_cache"
    fi
  fi
  [ -n "$_sdk" ] && export LIBRARY_PATH="$_sdk/usr/lib"
  unset _sdk _sdk_cache
fi

# Claude Code mouse click handling: 0 (set here) keeps it enabled; set to 1
# to disable it so terminal-native click behavior (text selection, etc.)
# keeps working.
export CLAUDE_CODE_DISABLE_MOUSE_CLICKS=0

# Don't cycle through completion matches on repeated Tab — just list them
# (AUTO_MENU is on by default in zsh).
unsetopt AUTO_MENU

# Bash-style completion: first Tab completes the common prefix, second Tab
# lists the ambiguous matches.
setopt BASH_AUTO_LIST

# History: macOS's /etc/zshrc already sets HISTFILE (~/.zsh_history), but with
# small limits (HISTSIZE=2000, SAVEHIST=1000). Keep far more, share history
# between concurrent terminals as commands run, drop consecutive duplicates,
# and skip commands typed with a leading space.
HISTFILE=${HISTFILE:-$HOME/.zsh_history}
HISTSIZE=100000
SAVEHIST=100000
setopt SHARE_HISTORY HIST_IGNORE_DUPS HIST_IGNORE_SPACE

# Prompt: user@host:dir%  — username red for root / green for normal users,
# hostname yellow, dir blue. zsh syntax: %{...%} wraps non-printing escapes,
# %F{color} sets color, %B bold (%b/%f reset), %n=user, %m=host, %1~=cwd
# (last component), %#=prompt char (% normally, # for root). %{\e]0;%m\a%}
# sets the terminal title to the hostname.
if [ "$EUID" -eq 0 ]; then
  export PROMPT=$'%{\e]0;%m\a%}%{%B%F{red}%}%n@%{%F{yellow}%}%m%{%b%f%}:%{%B%F{blue}%}%1~%{%b%f%}%# '
else
  export PROMPT=$'%{\e]0;%m\a%}%{%B%F{green}%}%n@%{%F{yellow}%}%m%{%b%f%}:%{%B%F{blue}%}%1~%{%b%f%}%# '
fi

# Keep PATH entries unique (drop duplicates) — zsh's equivalent of dedup.
typeset -U PATH

[ -f ~/.aliases ] && source ~/.aliases

# nvm (Node version manager), installed as a git clone at ~/.nvm — not via
# Homebrew, so there is only one copy. Loaded last so its `nvm use` PATH
# prepend wins over any Homebrew node. The default alias (set with
# `nvm alias default ...`) is what each new shell starts on.
#
# Wrapped in `if` with a trailing `:` so the file sources with status 0 when
# nvm is absent: this is the last block, and CI (which has no ~/.nvm) asserts
# `source .zshrc && ...`, so a bare `[ -s ... ] && ...` line would fail it.
export NVM_DIR="$HOME/.nvm"
if [ -s "$NVM_DIR/nvm.sh" ]; then
  \. "$NVM_DIR/nvm.sh"
  [ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"
  :
fi

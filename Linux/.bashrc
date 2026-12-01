# If not running interactively, stop here. This prevents the aliases,
# functions, and prompt below from being set up for non-interactive shells
# (e.g. scripts, scp/rsync, cron). $- holds the current shell flags; it
# contains 'i' only for interactive shells.
case $- in *i*) ;; *) return;; esac

# The user-specific dirs (Go toolchain, uv/local installs, ~/bin, opencode)
# are only added for non-root users — root doesn't need them and shouldn't run
# things out of a user's home. ~/.local/bin and ~/bin go to the front so
# uv-managed python/python3 win over the system ones; any existing copy is
# stripped first so nested shells don't accumulate duplicates. Each dir in the
# loop is prepended, so the resulting order is the reverse of the list:
# ~/.opencode/bin, ~/.local/bin, ~/bin (matching the macOS .zshrc). Note that
# this lets anything opencode ships in ~/.opencode/bin outrank uv's tools.
if [ "$EUID" -ne 0 ]; then
  case ":$PATH:" in *":/usr/local/go/bin:"*) ;; *) PATH="$PATH:/usr/local/go/bin" ;; esac
  # Cargo/Rust if installed (rustup writes ~/.cargo/env). Sourced before the
  # loop below, so ~/.cargo/bin ends up just behind those three dirs (on macOS
  # it sits second); either way it still precedes the system paths.
  [ -f "$HOME/.cargo/env" ] && source "$HOME/.cargo/env"
  for _d in "$HOME/bin" "$HOME/.local/bin" "$HOME/.opencode/bin"; do
    _p=":$PATH:"; _p=${_p//:$_d:/:}; _p=${_p#:}; _p=${_p%:}
    PATH="$_d${_p:+:$_p}"
  done
  unset _d _p
fi
export PATH

# Claude Code mouse click handling: 0 (set here) keeps it enabled; set to 1
# to disable it so terminal-native click behavior (text selection, etc.)
# keeps working.
export CLAUDE_CODE_DISABLE_MOUSE_CLICKS=0

# History: append to the history file instead of overwriting it, so
# concurrent terminals don't clobber each other's history; skip commands typed
# with a leading space and consecutive duplicates (ignoreboth); keep far more
# than bash's default of 500 entries.
shopt -s histappend
HISTCONTROL=ignoreboth
HISTSIZE=100000
HISTFILESIZE=100000

[ -f ~/.aliases ] && source ~/.aliases

# Escape sequence that sets the terminal window/tab title to the hostname (\h).
# \e]0; ... \a is the OSC "set title" control string; embedded in PS1 below so
# the title refreshes on every prompt.
TITLEBAR='\[\e]0;\h\a\]'

# Prompt: user@host:dir$  — username colored red for root / green for normal
# users (visual warning that you're root), hostname yellow, dir blue.
# \[...\] wraps non-printing escapes so bash computes line length correctly;
# 01;31=bold red, 01;32=bold green, 01;33=bold yellow, 01;34=bold blue, 00=reset.
if [ "$EUID" -eq 0 ]; then
  export PS1="${TITLEBAR}\[\033[01;31m\]\u@\[\033[01;33m\]\h\[\033[00m\]:\[\033[01;34m\]\W\[\033[00m\]\$ "
else
  export PS1="${TITLEBAR}\[\033[01;32m\]\u@\[\033[01;33m\]\h\[\033[00m\]:\[\033[01;34m\]\W\[\033[00m\]\$ "
fi

# The following lines were added by Docker Desktop to add commands to your PATH.
export PATH="$PATH:/Users/hu/.docker/bin"
# End of Docker Desktop section.

# POSIX login profile (shared by zsh and bash)

# Locale
if [ "$(id -u)" -eq 0 ]; then
  export LANG=C
else
  export LANG=ja_JP.UTF-8
fi

# Editor
export EDITOR=/usr/bin/vi

# Initialize Homebrew in login shells (Apple Silicon/Intel)
if [ -x "/opt/homebrew/bin/brew" ]; then
  eval "$({ /opt/homebrew/bin/brew shellenv; } 2>/dev/null)"
elif [ -x "/usr/local/bin/brew" ]; then
  eval "$({ /usr/local/bin/brew shellenv; } 2>/dev/null)"
elif command -v brew >/dev/null 2>&1; then
  eval "$(brew shellenv)"
fi

# Devbox global shellenv (if installed)
# Skip until the Nix volume is mounted; otherwise devbox tries to install Nix.
if command -v devbox >/dev/null 2>&1 && [ -d /nix/store ]; then
  # This profile needs POSIX shell syntax even when the login shell is fish.
  eval "$(SHELL=/bin/sh devbox global shellenv -q)"
fi

# Intel Macs (Homebrew in /usr/local): Nixpkgs dropped x86_64-darwin, so devbox
# packages are frozen there and current CLIs come from Homebrew. Let Homebrew
# win over the frozen devbox copies (dotfiles#6).
if [ "${HOMEBREW_PREFIX:-}" = "/usr/local" ]; then
  export PATH="/usr/local/bin:$PATH"
fi

# ~/.local/bin (herdr-core's hc, uv tools). Agents started by hc need `hc` on
# PATH; terminals on another machine only get it from the login profile.
if [ -d "$HOME/.local/bin" ]; then
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) export PATH="$HOME/.local/bin:$PATH" ;;
  esac
fi

# User bin (same as config.fish; also lets Herdr App find ~/bin/hc-chief)
if [ -d "$HOME/bin" ]; then
  case ":$PATH:" in
    *":$HOME/bin:"*) ;;
    *) export PATH="$HOME/bin:$PATH" ;;
  esac
fi


# Added by LM Studio CLI (lms)
export PATH="$PATH:/Users/hu/.lmstudio/bin"
# End of LM Studio CLI section


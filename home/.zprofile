# The following lines were added by Docker Desktop to add commands to your PATH.
export PATH="$PATH:/Users/hu/.docker/bin"
# End of Docker Desktop section.

# Load shared POSIX profile (env, Homebrew, devbox)
[ -f "$HOME/.profile" ] && . "$HOME/.profile"
# ~/.local/bin (herdr-core hc, Hermes Agent). Matches the PATH check in Hermes install.sh so it does not append its own line.
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) export PATH="$HOME/.local/bin:$PATH" ;;
esac

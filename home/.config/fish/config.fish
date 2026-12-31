# The following lines were added by Docker Desktop to add commands to your PATH.
export PATH="$PATH:/Users/hu/.docker/bin"
# End of Docker Desktop section.

##
# Setup shell
set -gx SHELL (status fish-path)

# Setup default editor
set -gx EDITOR vi

# Setup default pager
set -gx PAGER less

# setup direnv
which direnv > /dev/null; and direnv hook fish | source

# setup pyenv
if which pyenv > /dev/null
    status is-interactive; and pyenv init --path | source
    pyenv init - | source
end

# setup gcloud
# The next line updates PATH for the Google Cloud SDK.
if test -e "/opt/homebrew/Caskroom/google-cloud-sdk/latest/google-cloud-sdk/path.fish.inc"
    source "/opt/homebrew/Caskroom/google-cloud-sdk/latest/google-cloud-sdk/path.fish.inc"
end

# setup poetry
which poetry > /dev/null; and set -gx PATH ~/.poetry/bin $PATH

# pip cache
which pip > /dev/null; and set -gx PIP_DOWNLOAD_CACHE ~/.cache/pip

# iTerm
test -e /Users/hu/.iterm2_shell_integration.fish ; and source /Users/hu/.iterm2_shell_integration.fish ; or true

# ~/.local/bin (herdr-core's hc, uv tools); hc-started agents need `hc` on PATH
test -d ~/.local/bin ; and fish_add_path --global --prepend ~/.local/bin

# user bin
test -e ~/bin ; and set -gx PATH ~/bin $PATH

# Docker Desktop
test -f /Users/hu/.docker/init-fish.sh; and source /Users/hu/.docker/init-fish.sh

# Ollama configuration for Tailscale-only access (client side)
set -gx OLLAMA_HOST "imac-2020:11434"

# Homebrew: ensure PATH and completions
if test -x /opt/homebrew/bin/brew
    eval (/opt/homebrew/bin/brew shellenv)
else if test -x /usr/local/bin/brew
    eval (/usr/local/bin/brew shellenv)
end

if which brew > /dev/null 2>&1
    if test -d (brew --prefix)"/share/fish/completions"
        set -p fish_complete_path (brew --prefix)/share/fish/completions
    end
    if test -d (brew --prefix)"/share/fish/vendor_completions.d"
        set -p fish_complete_path (brew --prefix)/share/fish/vendor_completions.d
    end
end

# Devbox
# Skip until the Nix volume is mounted; otherwise devbox tries to install Nix.
if type -q devbox; and test -d /nix/store
    devbox global shellenv | source
end

# Intel Macs (Homebrew in /usr/local): devbox packages are frozen there
# (Nixpkgs dropped x86_64-darwin), so Homebrew's current CLIs win (dotfiles#6)
if test "$HOMEBREW_PREFIX" = /usr/local
    fish_add_path --global --move --prepend /usr/local/bin
end

# Added by LM Studio CLI (lms)
set -gx PATH $PATH /Users/hu/.lmstudio/bin
# End of LM Studio CLI section


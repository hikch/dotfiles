# users generic .zshrc file for zsh(1)

## Environment variable configuration
#
# SHELL (.profile is already loaded by .zprofile)
export SHELL=$(which zsh)


## Default shell configuration
#
# set prompt
#
autoload colors
colors

# auto change directory
#
setopt auto_cd

# auto directory pushd that you can get dirs list by cd -[tab]
#
setopt auto_pushd

# command correct edition before each completion attempt
#
setopt correct

# compacked complete list display
#
setopt list_packed

# no remove postfix slash of command line
#
setopt noautoremoveslash

# no beep sound when complete list displayed
#
setopt nolistbeep


## Keybind configuration
#
# emacs like keybind (e.x. Ctrl-a gets to line head and Ctrl-e gets
#   to end) and something additions
#
bindkey -e
bindkey "^[[1~" beginning-of-line # Home gets to line head
bindkey "^[[4~" end-of-line # End gets to line end
bindkey "^[[3~" delete-char # Del

# historical backward/forward search with linehead string binded to ^P/^N
#
autoload history-search-end
zle -N history-beginning-search-backward-end history-search-end
zle -N history-beginning-search-forward-end history-search-end
bindkey "^p" history-beginning-search-backward-end
bindkey "^n" history-beginning-search-forward-end
bindkey "\\ep" history-beginning-search-backward-end
bindkey "\\en" history-beginning-search-forward-end

# reverse menu completion binded to Shift-Tab
#
bindkey "\e[Z" reverse-menu-complete


## Command history configuration
#
HISTFILE=${HOME}/.zsh_history
HISTSIZE=50000
SAVEHIST=50000
setopt hist_ignore_dups     # ignore duplication command history list
setopt share_history        # share command history data


## Completion configuration
#
fpath=(${HOME}/.zsh/functions/Completion ${fpath})
autoload -U compinit
compinit


## zsh editor
#
autoload zed


## Prediction configuration
#
#autoload predict-on
#predict-off


## Alias configuration
#
# expand aliases before completing
#
setopt complete_aliases     # aliased ls needs if file/dir completions work

# Load shared aliases and terminal colors
[ -f "$HOME/.shellrc" ] && . "$HOME/.shellrc"


## terminal configuration
#
# set terminal title including current directory
#
case "${TERM}" in
xterm|xterm-color|xterm-16color|xterm-256color|kterm|kterm-color)
    precmd() {
        echo -ne "\033]0;${USER}@${HOST%%.*}:${PWD}\007"
    }
    ;;
esac

## load user .zshrc configuration file
#
for s in `ls -1 ${HOME}/.zsh.d/zshrc.*`
do
    source $s
done

[ -f ~/.fzf.zsh ] && source ~/.fzf.zsh

# Docker Desktop initialization (only if installed)
[ -f ~/.docker/init-zsh.sh ] && source ~/.docker/init-zsh.sh

# Added by LM Studio CLI (lms)
export PATH="$PATH:/Users/hu/.lmstudio/bin"
# End of LM Studio CLI section
# ~/.local/bin (herdr-core hc, Hermes Agent). Matches the PATH check in Hermes install.sh so it does not append its own line.
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) export PATH="$HOME/.local/bin:$PATH" ;;
esac

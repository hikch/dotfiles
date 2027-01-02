#!/bin/sh

#
# Utils
#

p_header() {
    printf "⇒ %s\n" "$*"
}

p_info() {
    printf "💡 %s\n" "$*"
}

p_error() {
    printf "⚠️  %s\n" "$*"
}

p_done() {
    printf "✔ %s\n" "$*"
}

is_exists() {
    command -v "$1" > /dev/null 2>&1
}

#
# functions
#

is_install_unix_tooles() {
    if [ "$(uname -s)" = 'Darwin' ]; then
        if [ "$(xcode-select -p)" = "" ]; then
            p_error "Not installed command line tools!"
            p_info "Run 'xcode-select --install' to install Command Line Tools."
            exit 1
        fi
    fi
    if ! is_exists "make"; then
        p_error "make required!"
        exit 1
    fi
}

download_archive() (
    if ! archive=$(mktemp); then
        p_error "Could not create a temporary file for the dotfiles archive."
        exit 1
    fi
    trap 'rm -f "$archive"' 0

    if is_exists "curl"; then
        curl -fL "$DOTFILES_GITHUB_ARCH" > "$archive"
    else
        wget -O - "$DOTFILES_GITHUB_ARCH" > "$archive"
    fi || {
        p_error "Could not download the dotfiles archive."
        exit 1
    }

    if ! tar -xvzf - < "$archive" || [ ! -d "$DOTFILES_GITHUB_DIR" ]; then
        p_error "Could not extract the dotfiles archive."
        exit 1
    fi
)

download_dotfiles() {
    p_header "Downloading dotfiles..."

    if is_exists "git"; then
        # --recursive equals to ...
        # git submodule init
        # git submodule update
        if ! git clone --recursive "$DOTFILES_GITHUB" "$DOTFILES_DIR"; then
            p_error "Could not clone dotfiles into $DOTFILES_DIR."
            return 1
        fi

    elif is_exists "curl" || is_exists "wget"; then
        download_archive || return 1
        if ! mv -f "$DOTFILES_GITHUB_DIR" "$DOTFILES_DIR"; then
            p_error "Could not move the extracted dotfiles to $DOTFILES_DIR."
            return 1
        fi

    else
        p_error "curl or wget required"
        return 1
    fi

    p_done "Downloaded dotfiles."
}


deploy_dotfiles() {
    p_header "Deploying dotfiles to $DOTFILES_DIR..."

    if ! (cd "$DOTFILES_DIR" && make deploy); then
        p_error "Could not deploy dotfiles from $DOTFILES_DIR."
        return 1
    fi

    p_info 'Run `make init` if you need to initialize the software for setup.'
    p_done 'Deployed dotfiles'
}

#
# main
#

DOTFILES_GITHUB=https://github.com/hikch/dotfiles
DOTFILES_GITHUB_REPO=${DOTFILES_GITHUB}.git
DOTFILES_GITHUB_ARCH=${DOTFILES_GITHUB}/archive/main.tar.gz
DOTFILES_GITHUB_DIR=dotfiles-main

# Set DOTFILES_DIR as default variable
if [ -z "${DOTFILES_DIR:-}" ]; then
    DOTFILES_DIR=~/dotfiles; export DOTFILES_DIR
fi

if [ -e "$DOTFILES_DIR" ] || [ -L "$DOTFILES_DIR" ]; then
    p_error "$DOTFILES_DIR: already exists"
    p_info "To deploy an existing checkout, run: cd \"$DOTFILES_DIR\" && make deploy"
    exit 1
fi

is_install_unix_tooles &&
    download_dotfiles &&
    deploy_dotfiles

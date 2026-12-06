# A system zshrc may have run compinit already (NixOS, Ubuntu). compinit defines compdef.
if (( ! ${+functions[compdef]} )); then
  autoload -Uz compinit
  () {
    local dump=${ZDOTDIR:-$HOME}/.zcompdump
    # Glob qualifiers do not expand inside [[ ]], so test the match as an array.
    local -a fresh=($dump(N.mh-24))
    if (( $#fresh )); then
      compinit -C -d $dump
    else
      compinit -d $dump
      # compinit keeps an unchanged dump, so mark the check as done.
      touch $dump
    fi
  }
fi

zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}'
zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"
# plugins.zsh switches this to "no" when fzf-tab loads.
zstyle ':completion:*' menu select

setopt AUTO_MENU
setopt AUTO_LIST
setopt MARK_DIRS

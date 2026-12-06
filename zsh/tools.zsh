# fzf, fd and zoxide are optional. Each block does nothing when its tool is missing.

if (( ${+commands[fzf]} )); then
  export FZF_DEFAULT_OPTS='--height 40% --layout=reverse --border'

  # Debian and Ubuntu name the fd binary fdfind.
  if (( ${+commands[fd]} || ${+commands[fdfind]} )); then
    export FZF_DEFAULT_COMMAND="${${commands[fd]:+fd}:-fdfind} --type f --hidden --follow --exclude .git"
    export FZF_CTRL_T_COMMAND=$FZF_DEFAULT_COMMAND
  fi

  # NixOS programs.fzf loads these from /etc/zshrc. Otherwise use the distro's files, then fzf itself.
  typeset -ga _dotfiles_fzf_files=()
  () {
    local name marker dir
    for name marker in key-bindings fzf-history-widget completion fzf-completion; do
      zle -la $marker 2>/dev/null && continue
      for dir in /usr/share/fzf /usr/share/zsh/plugins/fzf /usr/share/doc/fzf/examples; do
        if [[ -r $dir/$name.zsh ]]; then
          _dotfiles_fzf_files+=($dir/$name.zsh)
          break
        fi
      done
    done
  }
  for _dotfiles_rc in $_dotfiles_fzf_files; do
    source $_dotfiles_rc
  done
  if ! zle -la fzf-history-widget 2>/dev/null && fzf --zsh >/dev/null 2>&1; then
    source <(fzf --zsh)
  fi
  unset _dotfiles_rc _dotfiles_fzf_files
fi

if (( ${+commands[zoxide]} )); then
  # The init script changes only with the binary. Store paths keep a fixed mtime, so the cache records the path too.
  () {
    local bin=${commands[zoxide]:A} cache=${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/zoxide.zsh first=""
    [[ -r $cache ]] && read -r first <$cache
    if [[ $first != "# $bin" || $bin -nt $cache ]]; then
      mkdir -p ${cache:h}
      { print -r -- "# $bin" && zoxide init zsh } >|$cache.$$ && mv -f $cache.$$ $cache
    fi
    typeset -g _dotfiles_zoxide=$cache
  }
  source $_dotfiles_zoxide
  unset _dotfiles_zoxide
fi

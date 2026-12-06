# fzf, fd and zoxide are optional. Each block does nothing when its tool is missing.

# Sets REPLY to a file holding the output of the command, rerun only when the binary changes. The caller sources
# it at top level. Store paths keep a fixed mtime, so the cache records the path too.
dotfiles_init_cache() {
  local bin=${commands[$1]:A} cache=${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/$1.zsh first=""
  [[ -r $cache ]] && read -r first <$cache
  if [[ $first != "# $bin" || $bin -nt $cache ]]; then
    # A read-only cache skips the tool quietly.
    if ! { mkdir -p ${cache:h} && { print -r -- "# $bin" && "$@" } >|$cache.$$ } 2>/dev/null; then
      rm -f $cache.$$ 2>/dev/null
      return 1
    fi
    mv -f $cache.$$ $cache
  fi
  REPLY=$cache
}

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
    local name marker dir loaded=0 missing=0
    for name marker in key-bindings fzf-history-widget completion fzf-completion; do
      if zle -la $marker 2>/dev/null; then
        loaded=1
        continue
      fi
      for dir in /usr/share/fzf /usr/share/zsh/plugins/fzf /usr/share/doc/fzf/examples; do
        if [[ -r $dir/$name.zsh ]]; then
          _dotfiles_fzf_files+=($dir/$name.zsh)
          continue 2
        fi
      done
      missing=1
    done
    # fzf --zsh prints both parts, so it replaces the files only when neither part is loaded yet.
    # fzf before 0.48 has no --zsh.
    if (( missing && !loaded )) && dotfiles_init_cache fzf --zsh; then
      _dotfiles_fzf_files=($REPLY)
    fi
  }
  for _dotfiles_rc in $_dotfiles_fzf_files; do
    source $_dotfiles_rc
  done
  unset _dotfiles_rc _dotfiles_fzf_files
fi

if (( ${+commands[zoxide]} )) && dotfiles_init_cache zoxide init zsh; then
  source $REPLY
fi

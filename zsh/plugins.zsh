# Plugin data and lookup only. zshrc loads the plugins; install.sh asks which ones are missing.

# Name, file inside the plugin directory, and a function the plugin defines. zshrc loads them in this order:
# fzf-tab after compinit, and syntax highlighting after every other widget.
typeset -ga dotfiles_plugins=(
  fzf-tab fzf-tab.plugin.zsh fzf-tab-complete
  zsh-autosuggestions zsh-autosuggestions.zsh _zsh_autosuggest_start
  zsh-syntax-highlighting zsh-syntax-highlighting.zsh _zsh_highlight
)

# Directories holding one directory per plugin: install.sh's clones, then Arch and Alpine, then Debian.
# The NixOS module puts its store paths first.
typeset -gaU dotfiles_plugin_dirs
dotfiles_plugin_dirs+=(
  ${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/plugins
  /usr/share/zsh/plugins
  /usr/share
)

# Sets REPLY to the file for plugin $1 named $2, so the caller can source it at top level.
dotfiles_find_plugin() {
  local dir
  for dir in $dotfiles_plugin_dirs; do
    if [[ -r $dir/$1/$2 ]]; then
      REPLY=$dir/$1/$2
      return 0
    fi
  done
  return 1
}

dotfiles_missing_plugins() {
  local name file marker
  for name file marker in $dotfiles_plugins; do
    dotfiles_find_plugin $name $file || print -r -- $name
  done
}

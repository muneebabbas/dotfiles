# Sourced inside the shell under test. The markers are computed, so the echoed command line never matches them.
print -r -- "BEGIN$((40 + 2))"
print -r -- "fzf-tab=${+functions[fzf-tab-complete]}"
print -r -- "autosuggestions=${+functions[_zsh_autosuggest_start]}"
print -r -- "highlighting=${+functions[_zsh_highlight]}"
print -r -- "compdef=${+functions[compdef]}"
print -r -- "prompt=${+functions[__build_prompt]}${+functions[__build_rprompt]}"
print -r -- "line-finish=${(M)${(f)"$(add-zle-hook-widget -L zle-line-finish)"}:#*__prompt_line_finish*}"
() {
  local menu
  zstyle -s ':completion:*' menu menu
  print -r -- "menu=$menu"
}
print -r -- "has-fzf=${+commands[fzf]}"
print -r -- "fzf-widget=$(zle -la fzf-history-widget && print 1 || print 0)"
print -r -- "has-zoxide=${+commands[zoxide]}"
print -r -- "zoxide=${+functions[__zoxide_z]}"
print -r -- "order=${dotfiles_test_order[*]}"
print -r -- "zsh-dir=$dotfiles_zsh_dir"
print -r -- "dotfiles=$(dotfiles help 2>&1 | grep -c '^  update')"
print -r -- "END$((40 + 2))"

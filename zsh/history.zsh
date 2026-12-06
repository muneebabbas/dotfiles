HISTFILE=~/.zsh_history
# HIST_EXPIRE_DUPS_FIRST needs room above SAVEHIST to drop duplicates first.
HISTSIZE=12000
SAVEHIST=10000
HISTORY_IGNORE='(ls|ll|la|cd|pwd|bg|fg|history|clear)'

# SHARE_HISTORY writes each command as it runs. zsh documents INC_APPEND_HISTORY* as exclusive with it.
setopt SHARE_HISTORY
setopt EXTENDED_HISTORY
setopt HIST_IGNORE_DUPS
setopt HIST_IGNORE_SPACE
setopt HIST_EXPIRE_DUPS_FIRST
setopt HIST_FIND_NO_DUPS

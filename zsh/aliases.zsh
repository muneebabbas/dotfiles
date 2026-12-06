alias ls='ls --color=auto'
alias ll='ls -lh'
alias la='ls -lAh'
alias l='ls -CF'

alias grep='grep --color=auto'
# GNU grep warns that fgrep and egrep are obsolete.
alias fgrep='grep -F --color=auto'
alias egrep='grep -E --color=auto'

alias ..='cd ..'
alias ...='cd ../..'
alias ....='cd ../../..'
alias .....='cd ../../../..'

alias rm='rm -i'
alias cp='cp -i'
alias mv='mv -i'

alias c='clear'
alias h='history'
alias j='jobs -l'
alias path='print -rl -- $path'

alias df='df -h'
alias du='du -h'
alias dud='du -d 1 -h'
alias duf='du -sh *'

mkcd() {
  mkdir -p -- "$1" && cd -- "$1"
}

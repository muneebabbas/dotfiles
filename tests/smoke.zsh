#!/usr/bin/env zsh
# Starts an interactive login zsh on a pseudo-terminal and checks what ~/.zshrc loaded.
# SMOKE_ORDER, when set, is the expected order of the files that append to dotfiles_test_order.

zmodload zsh/zpty zsh/zselect || exit 1

probe=${0:A:h}/probe.zsh
transcript=""

fail() {
  print -u2 -r -- "FAIL: $*"
  print -u2 -r -- "--- transcript ---"
  print -u2 -r -- "${transcript//$'\r'/}"
  zpty -d shell 2>/dev/null
  exit 1
}

# Reads output until it matches the pattern, or fails after $2 seconds.
expect() {
  local chunk deadline=$(( SECONDS + ${2:-60} ))
  while (( SECONDS < deadline )); do
    if zpty -r -t shell chunk; then
      transcript+=$chunk
      [[ $transcript == $~1 ]] && return 0
    else
      zselect -t 10
    fi
  done
  fail "timed out waiting for $1"
}

export TERM=xterm-256color
zpty shell zsh -il
expect '*╰─*'
# A new pty has no width, and zsh shows RPROMPT only when it fits.
zpty -w shell 'stty cols 120 rows 40'
expect '*stty*╰─*'

zpty -w shell "source ${(q)probe}"
expect '*END42*'

zpty -w shell 'sleep 1.2'
expect '*sleep*1.[2-9]s*'

zpty -w shell 'exit'
expect '*' 1
zpty -d shell 2>/dev/null

clean=${transcript//$'\r'/}
for pattern in '*command not found*' '*no such file or directory*' '*parse error*' '*bad pattern*' \
  '*permission denied*' '*insecure*' '*(zshrc|.zsh):<->: *' '*zsh: *'; do
  [[ $clean == ${~pattern} ]] && fail "output matches $pattern"
done

# The system zshrc may run compinit (NixOS, Ubuntu). Either way it must run once.
compinit_calls=${#${(M)${(f)"$(zsh -i -x -c exit 2>&1)"}:#*> compinit( *|)}}
(( compinit_calls == 1 )) || fail "compinit ran $compinit_calls times"

typeset -A got
for line in ${(f)${${clean#*BEGIN42$'\n'}%%END42*}}; do
  got[${line%%=*}]=${line#*=}
done

expect_value() {
  [[ ${got[$1]} == "$2" ]] || fail "$1 is '${got[$1]}', expected '$2'"
}
expect_value fzf-tab 1
expect_value autosuggestions 1
expect_value highlighting 1
expect_value compdef 1
expect_value prompt 11
[[ ${got[line-finish]} == *__prompt_line_finish* ]] || fail "transient prompt hook missing"
expect_value menu no
expect_value fzf-widget ${got[has-fzf]}
expect_value zoxide ${got[has-zoxide]}
[[ -z ${SMOKE_ORDER+x} ]] || expect_value order $SMOKE_ORDER

print -r -- "ok: interactive zsh loaded the prompt, plugins and tools without errors (fzf=${got[has-fzf]} zoxide=${got[has-zoxide]})"

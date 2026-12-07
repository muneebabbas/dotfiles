#!/usr/bin/env zsh
# Starts an interactive login zsh on a pseudo-terminal and checks what ~/.zshrc loaded.
# SMOKE_ORDER, when set, is the expected order of the files that append to dotfiles_test_order.

zmodload zsh/zpty zsh/zselect zsh/datetime || exit 1

probe=${0:A:h}/probe.zsh
prompt_probe=${0:A:h}/prompt-line.zsh
transcript=""
tmp=$(mktemp -d) || exit 1

fail() {
  print -u2 -r -- "FAIL: $*"
  print -u2 -r -- "--- transcript ---"
  print -u2 -r -- "${transcript//$'\r'/}"
  zpty -d shell 2>/dev/null
  rm -rf $tmp
  exit 1
}

# Appends output to the transcript. fzf --height asks the terminal for the cursor position, so answer like one.
read_chunk() {
  local chunk
  zpty -r -t shell chunk || return 1
  transcript+=$chunk
  [[ $chunk == *$'\e[6n'* ]] && zpty -w -n shell $'\e[20;1R'
  return 0
}

# Reads output until the transcript from offset $3 on matches the pattern, or fails after $2 seconds.
expect() {
  local deadline=$(( SECONDS + ${2:-60} ))
  while (( SECONDS < deadline )); do
    if read_chunk; then
      [[ ${transcript[${3:-1},-1]} == $~1 ]] && return 0
    else
      zselect -t 10
    fi
  done
  fail "timed out waiting for $1"
}

# Reads whatever arrives within $1 hundredths of a second.
drain() {
  local deadline=$(( EPOCHREALTIME + $1 / 100.0 ))
  while (( EPOCHREALTIME < deadline )); do
    read_chunk || zselect -t 10
  done
}

mkdir $tmp/tab && touch $tmp/tab/smoke-tab-{alpha,beta}
# Prints the first line of the current prompt, tagged $1, and stores it in $line.
prompt_line() {
  zpty -w shell "prompt_tag=$1 source ${(q)prompt_probe}"
  expect "*PL45-$1:*:END45*"
  line=${${transcript##*PL45-$1:}%%:END45*}
}

mkdir -p $tmp/n/project && git -C $tmp/n/project init -q -b revert-70-claude/bws-secrets-68-and-more ||
  fail "cannot create the narrow prompt repository"
# PROMPT_SUBST must not run commands from a directory or branch name.
inject=$tmp/'$(touch dir-pwned)'
mkdir $inject && git -C $inject init -q -b '$(touch${IFS}branch-pwned)' repo || fail "cannot create the test repository"

export TERM=xterm-256color
zpty shell zsh -il
expect '*╰─*'
# A new pty has no width, and zsh shows RPROMPT only when it fits.
zpty -w shell 'stty cols 120 rows 40'
expect '*stty*╰─*'

zpty -w shell "source ${(q)probe}"
expect '*END42*'

typeset -A got
for line in ${(f)${${${transcript//$'\r'/}#*BEGIN42$'\n'}%%END42*}}; do
  got[${line%%=*}]=${line#*=}
done

zpty -w shell 'sleep 1.2'
expect '*sleep*1.[2-9]s*'

# An ambiguous Tab lists both files, through fzf-tab when fzf exists and the completion menu otherwise.
zpty -w shell "cd ${(q)tmp}/tab"
zpty -w -n shell 'print -r -- TAB$((40 + 3)) smoke-tab-'$'\t'
expect '*alpha*beta*'
if (( got[has-fzf] )); then
  # Enter picks the first match in fzf and returns to the command line.
  zpty -w -n shell $'\r'
  drain 100
  zpty -w -n shell $'\r'
  expect '*TAB43 smoke-tab-alpha*'
else
  zpty -w -n shell $'\r'
  expect '*TAB43 smoke-tab-*'
fi

zpty -w shell "cd ${(q)inject}/repo"
zpty -w shell 'print -r -- INJ$((40 + 4))'
expect '*INJ44*'

# The full prompt fits 120 columns. In a narrow terminal the prompt drops the user and the joining words,
# abbreviates the parent folders and cuts the middle out of the branch so the line fits.
# The width leaves the same room for the branch whatever the host name.
narrow_cols=$(( 40 + ${#${(%):-%m}} ))
zpty -w shell "cd ${(q)tmp}/n/project"
prompt_line wide
[[ $line == *@*' in '*/n/project' on revert-70-claude/bws-secrets-68-and-more' ]] || fail "wide prompt: $line"

# Resizing the terminal under an idle prompt redraws it, as rotating a phone does.
zpty -w shell 'print -r -- "TTY$((40 + 6)):$TTY:"'
expect '*TTY46:*:*'
tty=${${transcript##*TTY46:}%%:*}
drain 50
mark=$(( ${#transcript} + 1 ))
stty -F $tty cols $narrow_cols || fail "cannot resize $tty"
expect '*/project*revert*…*-and-more*' 10 $mark

prompt_line narrow
[[ $line == '╭─ '* && $line != *(@|' in '|' on ')* && $line == *'/project revert'*…*'-and-more' ]] ||
  fail "narrow prompt: $line"
# A C locale counts bytes, so count each of these characters as the one column it takes.
columns=${${${line//╭/.}//─/.}//…/.}
(( ${#columns} < narrow_cols )) || fail "the narrow prompt is ${#columns} of $narrow_cols columns: $line"

zpty -w shell 'PROMPT_VARIANT=full'
prompt_line forced-full
[[ $line == *' in '*' on revert-70-claude/bws-secrets-68-and-more' ]] || fail "PROMPT_VARIANT=full: $line"
zpty -w shell 'stty cols 120; PROMPT_VARIANT=narrow'
prompt_line forced-narrow
[[ $line != *' in '* && $line == *'/project revert-70-claude/bws-secrets-68-and-more' ]] ||
  fail "PROMPT_VARIANT=narrow: $line"
zpty -w shell "unset PROMPT_VARIANT; stty cols $narrow_cols"

# The narrow prompt shortens a crafted name but must not run it either.
zpty -w shell "cd ${(q)inject}/repo"
prompt_line crafted
[[ $line == *'repo $(t'* ]] || fail "narrow prompt in the crafted repository: $line"

zpty -w shell 'exit'
expect '*' 1
zpty -d shell 2>/dev/null

clean=${transcript//$'\r'/}
for pattern in '*command not found*' '*no such file or directory*' '*parse error*' '*bad pattern*' \
  '*permission denied*' '*insecure*' '*(zshrc|.zsh):<->: *' '*zsh: *' '*\[<->\] <->*'; do
  [[ $clean == ${~pattern} ]] && fail "output matches $pattern"
done

# Only the prompt prints the branch name.
[[ $clean == *'$(touch${IFS}branch-pwned)'* ]] || fail "the prompt did not show the branch"
pwned=($tmp/**/*-pwned(N.))
(( $#pwned == 0 )) || fail "the prompt ran a command from a name: $pwned"

trace=("${(@f)$(zsh -i -x -c exit 2>&1)}")

# The system zshrc may run compinit (NixOS, Ubuntu). Either way it must run once.
compinit_calls=${#${(M)trace:#*> compinit( *|)}}
(( compinit_calls == 1 )) || fail "compinit ran $compinit_calls times"

# Syntax highlighting wraps the widgets that exist when it loads, so it must load after every other one.
# Known file names only, because HOME or a store hash may contain "fzf" or "zoxide".
sources=(${${(M)trace:#*> source *}##*> source })
highlight=${sources[(I)*/zsh-syntax-highlighting.zsh]}
suggest=${sources[(I)*/zsh-autosuggestions.zsh]}
tab=${sources[(I)*/fzf-tab.plugin.zsh]}
(( highlight )) || fail "syntax highlighting was not sourced: $sources"
(( suggest )) || fail "autosuggestions was not sourced: $sources"
(( tab || ! got[has-fzf] )) || fail "fzf-tab was not sourced: $sources"
last_widget=${sources[(I)(*/dotfiles/(fzf|zoxide).zsh|*/fzf(|/examples)/(key-bindings|completion).zsh|*/fzf-tab.plugin.zsh|*/zsh-autosuggestions.zsh)]}
(( highlight > last_widget )) || fail "syntax highlighting loaded before another widget: $sources"
(( tab < suggest || ! got[has-fzf] )) || fail "fzf-tab loaded after autosuggestions: $sources"

# compinit reuses a dump younger than 24 hours, and a full run marks the dump fresh.
zdot=$tmp/zdot
mkdir $zdot
completion() { ZDOTDIR=$zdot zsh -f -x -c "source ${(q)got[zsh-dir]}/completion.zsh" 2>&1 }
[[ $(completion) == *'> compinit -d '* && -e $zdot/.zcompdump ]] || fail "the first start did not build the dump"
[[ $(completion) == *'> compinit -C -d '* ]] || fail "a fresh dump was not reused"
strftime -s stamp %Y%m%d%H%M $(( EPOCHSECONDS - 2 * 86400 ))
touch -t $stamp $zdot/.zcompdump
[[ $(completion) == *'> compinit -d '* ]] || fail "a stale dump was reused"
fresh=($zdot/.zcompdump(N.mh-24))
(( $#fresh )) || fail "a full compinit left the dump stale"

expect_value() {
  [[ ${got[$1]} == "$2" ]] || fail "$1 is '${got[$1]}', expected '$2'"
}
expect_value fzf-tab ${got[has-fzf]}
expect_value autosuggestions 1
expect_value highlighting 1
expect_value compdef 1
expect_value prompt 11
[[ ${got[line-finish]} == *__prompt_line_finish* ]] || fail "transient prompt hook missing"
if (( got[has-fzf] )); then expect_value menu no; else expect_value menu select; fi
expect_value fzf-widget ${got[has-fzf]}
expect_value zoxide ${got[has-zoxide]}
expect_value dotfiles 1
[[ -z ${SMOKE_ORDER+x} ]] || expect_value order $SMOKE_ORDER

rm -rf $tmp
print -r -- "ok: interactive zsh loaded the prompt, plugins and tools without errors (fzf=${got[has-fzf]} zoxide=${got[has-zoxide]})"

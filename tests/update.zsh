#!/usr/bin/env zsh
# Checks dotfiles status and update and the login reminder against a clone of a local bare upstream.
# Usage: tests/update.zsh CLONE UPSTREAM
# CLONE must be on a branch that tracks UPSTREAM, and its committed tree must hold these dotfiles. The test
# links ~/.zshrc to CLONE and adds commits to UPSTREAM. UPDATE_FLAGS is passed to dotfiles update.

zmodload zsh/zpty zsh/zselect zsh/datetime || exit 1

clone=${1:?usage: tests/update.zsh CLONE UPSTREAM} upstream=${2:?usage: tests/update.zsh CLONE UPSTREAM}
tmp=$(mktemp -d) || exit 1
export XDG_CACHE_HOME=$tmp/cache
unset DOTFILES_UPDATE_CHECK DOTFILES_UPDATE_INTERVAL
state=$XDG_CACHE_HOME/dotfiles/update-check
transcript=""

cleanup() {
  zpty -d shell 2>/dev/null
  kill_matching $tmp/bin/git-remote-slow
  kill_matching "dotfiles-fetch*$tmp/"
  git -C $clone remote set-url origin $upstream
  chmod -R u+w $tmp
  rm -rf $tmp
}

fail() {
  print -u2 -r -- "FAIL: $*"
  [[ -n $transcript ]] && print -u2 -r -- "--- transcript ---"$'\n'"${transcript//$'\r'/}"
  cleanup
  exit 1
}

# Prints the PIDs of processes whose command line contains $1.
matching() {
  local f
  for f in /proc/<->/cmdline(N); do
    { [[ $(<$f) == *${~1}* ]] } 2>/dev/null && print -r -- ${${f%/cmdline}#/proc/}
  done
}

kill_matching() {
  local -a pids=($(matching $1))
  (( $#pids )) && kill $pids 2>/dev/null
  return 0
}

# Waits for the background fetch to finish. Right after the start returns, the fork may not have exec'd yet, and a
# local fetch may finish between two polls, so give it two seconds to appear.
wait_fetch() {
  local appear=$(( EPOCHREALTIME + 2 )) deadline=$(( SECONDS + 30 ))
  while [[ -z $(matching "dotfiles-fetch*$tmp/") ]] && (( EPOCHREALTIME < appear )); do
    zselect -t 2
  done
  while [[ -n $(matching "dotfiles-fetch*$tmp/") ]]; do
    (( SECONDS < deadline )) || fail "the background fetch did not finish"
    zselect -t 10
  done
}

branch=$(git -C $clone symbolic-ref -q --short HEAD) || fail "$clone is not on a branch"
ln -sfn $clone/zsh/zshrc ~/.zshrc
upstream_git=(git -C $upstream -c user.name=test -c user.email=test@localhost)
clone_git=(git -C $clone -c user.name=test -c user.email=test@localhost)

advance() {
  "${upstream_git[@]}" update-ref refs/heads/$branch \
    $("${upstream_git[@]}" commit-tree "$branch^{tree}" -p $branch -m advance) || fail "cannot advance the upstream"
}
clone_head() { git -C $clone rev-parse HEAD }
# An interactive shell without the reminder, and a start with it. Without a terminal, fzf's key bindings fail
# to restore the zle option, so that message is dropped.
without_zle() {
  local line
  local -a kept
  while IFS= read -r line; do
    [[ $line == *"can't change option: zle" ]] || kept+=($line)
  done
  print -rn -- ${(F)kept}
}
run() { DOTFILES_UPDATE_CHECK=0 zsh -ic "$1" 2>&1 | without_zle }
start() { zsh -ic exit 2>&1 | without_zle }
expect_in() { [[ $2 == *"$1"* ]] || fail "expected '$1' in: $2" }
expect_empty() { [[ -z $2 ]] || fail "$1 printed: $2" }

# --- status ---
git -C $clone fetch -q
out=$(run 'dotfiles status')
expect_in "0 behind, 0 ahead" $out
expect_in "tree:     clean" $out
advance
git -C $clone fetch -q
expect_in "1 behind, 0 ahead" "$(run 'dotfiles status')"

# --- update refuses a diverged branch and a dirty tree ---
"${clone_git[@]}" commit -q --allow-empty -m local
before=$(clone_head)
expect_in "1 behind, 1 ahead" "$(run 'dotfiles status')"
out=$(run 'dotfiles update; print rc=$?')
expect_in "has diverged from upstream" $out
expect_in "rc=1" $out
[[ $(clone_head) == $before ]] || fail "update moved a diverged branch"
git -C $clone reset -q --hard HEAD~1

before=$(clone_head)
print change >>$clone/README.md
expect_in "1 changed file" "$(run 'dotfiles status')"
out=$(run 'dotfiles update; print rc=$?')
expect_in "has uncommitted changes" $out
expect_in "rc=1" $out
[[ $(clone_head) == $before ]] || fail "update moved a dirty tree"
git -C $clone checkout -q -- README.md

# --- the reminder ---
out=$(DOTFILES_UPDATE_INTERVAL=0 start)
expect_empty "a start that fetches" $out
wait_fetch
[[ $(<$state) == <->" 1" ]] || fail "the background fetch recorded '$(<$state)', expected 1 commit behind"
[[ $(start) == "dotfiles: 1 new commit, run dotfiles update" ]] || fail "no reminder when behind: $(start)"
expect_empty "a start with DOTFILES_UPDATE_CHECK=0" "$(DOTFILES_UPDATE_CHECK=0 start)"
expect_empty "a non-interactive shell" "$(zsh -c 'source ~/.zshrc' 2>&1 | without_zle)"

# A count from the last fetch is checked again, so a pull outside dotfiles update silences the reminder.
git -C $clone merge -q --ff-only '@{upstream}'
expect_empty "a start after a manual pull" "$(start)"
git -C $clone reset -q --hard HEAD~1

# --- the interval ---
rm -rf $XDG_CACHE_HOME
expect_empty "a non-interactive shell" "$(DOTFILES_UPDATE_INTERVAL=0 zsh -c 'source ~/.zshrc' 2>&1 | without_zle)"
[[ ! -e $state ]] || fail "a non-interactive shell started a fetch"
expect_empty "a start with DOTFILES_UPDATE_CHECK=0" "$(DOTFILES_UPDATE_CHECK=0 DOTFILES_UPDATE_INTERVAL=0 start)"
[[ ! -e $state ]] || fail "DOTFILES_UPDATE_CHECK=0 started a fetch"

mkdir -p ${state:h}
print -r -- "$(( EPOCHSECONDS - 600 )) 0" >$state
recent=$(<$state)
DOTFILES_UPDATE_INTERVAL=3600 start >/dev/null
[[ -z $(matching "dotfiles-fetch*$tmp/") && $(<$state) == $recent ]] || fail "a fetch started within the interval"
print -r -- "$(( EPOCHSECONDS - 7200 )) 0" >$state
DOTFILES_UPDATE_INTERVAL=3600 start >/dev/null
wait_fetch
read -r -A fetched <$state
(( fetched[1] >= EPOCHSECONDS - 60 )) || fail "no fetch after the interval: $fetched"

# --- failures stay quiet ---
git -C $clone remote set-url origin $tmp/missing.git
rm -rf $XDG_CACHE_HOME
expect_empty "a start with a missing upstream" "$(DOTFILES_UPDATE_INTERVAL=0 start)"
wait_fetch
git -C $clone remote set-url origin $upstream

git -C $clone checkout -q --detach
rm -rf $XDG_CACHE_HOME
expect_empty "a start on a detached HEAD" "$(DOTFILES_UPDATE_INTERVAL=0 start)"
[[ ! -e $state ]] || fail "a detached HEAD started a fetch"
expect_in "HEAD is detached" "$(run 'dotfiles update')"
git -C $clone checkout -q $branch

mkdir -p $tmp/nogit
ln -s ${commands[zsh]} $tmp/nogit/zsh
expect_empty "a start without git" "$(PATH=$tmp/nogit DOTFILES_UPDATE_INTERVAL=0 start)"
expect_in "git is not installed" "$(PATH=$tmp/nogit run 'dotfiles status')"

if (( EUID )); then
  mkdir -p $tmp/readonly && chmod 555 $tmp/readonly
  expect_empty "a start with a read-only cache" "$(XDG_CACHE_HOME=$tmp/readonly DOTFILES_UPDATE_INTERVAL=0 start)"
  [[ -z $(matching "dotfiles-fetch*$tmp/") ]] || fail "a read-only cache started a fetch, which would repeat on every start"
fi

# --- a due fetch to a hanging upstream neither blocks the prompt nor prints, and outlives the shell ---
mkdir -p $tmp/bin
print -r -- $'#!/bin/sh\nsleep 60' >$tmp/bin/git-remote-slow
chmod +x $tmp/bin/git-remote-slow
git -C $clone remote set-url origin slow::upstream
rm -rf $XDG_CACHE_HOME
export TERM=xterm-256color
started=$EPOCHREALTIME
zpty shell "cd ${(q)tmp} && PATH=${(q)tmp}/bin:\$PATH DOTFILES_UPDATE_INTERVAL=0 zsh -i"
deadline=$(( SECONDS + 30 ))
until [[ $transcript == *╰─* ]]; do
  (( SECONDS < deadline )) || fail "no prompt"
  if zpty -r -t shell chunk; then transcript+=$chunk; else zselect -t 1; fi
done
elapsed=$(( EPOCHREALTIME - started ))
(( elapsed < 3 )) || fail "the prompt took ${elapsed}s with a hanging upstream"
until [[ -n $(matching $tmp/bin/git-remote-slow) ]]; do
  (( SECONDS < deadline )) || fail "the background fetch did not start"
  zselect -t 10
done
zselect -t 50
zpty -w shell 'print -r -- zombies=${#${(M)${(f)"$(cat /proc/<->/stat(N) 2>/dev/null)"}:#*\) Z $$ *}} DONE$((40 + 5))'
until [[ $transcript == *DONE45* ]]; do
  (( SECONDS < deadline )) || fail "the shell stopped answering"
  if zpty -r -t shell chunk; then transcript+=$chunk; else zselect -t 1; fi
done
clean=${transcript//$'\r'/}
[[ $clean == *zombies=0* ]] || fail "the background fetch left a zombie"
for pattern in '*\[<->\] <->*' '*dotfiles*' '*fatal*' '*error*' '*zsh: *'; do
  [[ ${clean%%zombies=*} == ${~pattern} ]] && fail "a start with a due fetch printed $pattern"
done
zpty -w shell exit
zselect -t 50
zpty -d shell 2>/dev/null
[[ -n $(matching $tmp/bin/git-remote-slow) ]] || fail "the background fetch died with the shell"
transcript=""
kill_matching $tmp/bin/git-remote-slow
git -C $clone remote set-url origin $upstream

# --- update fast-forwards and reruns the updated installer ---
git clone -q $upstream $tmp/work
sed -i 's/^main "\$@"$/echo installer-from-update; main "$@"/' $tmp/work/install.sh
git -C $tmp/work -c user.name=test -c user.email=test@localhost commit -q -am "change the installer"
git -C $tmp/work push -q origin HEAD:$branch
tip=$(git -C $upstream rev-parse $branch)
rm -rf $XDG_CACHE_HOME
mkdir -p ${state:h}
print -r -- "$EPOCHSECONDS 2" >$state

out=$(run "command rm -f ~/.zshrc; dotfiles update $UPDATE_FLAGS; print rc=\$?")
expect_in "rc=0" $out
[[ $(clone_head) == $tip ]] || fail "update did not fast-forward to $tip: $out"
expect_in "fast-forwarded" $out
expect_in "installer-from-update" $out
expect_in "exec zsh" $out
[[ $(readlink ~/.zshrc) == $clone/zsh/zshrc ]] || fail "the installer did not relink ~/.zshrc: $out"
[[ -n $UPDATE_FLAGS ]] || expect_in "packages: already installed" $out
expect_empty "a start after the update" "$(start)"
expect_in "already up to date" "$(run "dotfiles update $UPDATE_FLAGS")"

cleanup
print -r -- "ok: dotfiles status, update and the login reminder"

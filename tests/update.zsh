#!/usr/bin/env zsh
# Checks dotfiles status and update and the login reminder against a clone of a local bare upstream.
# Usage: tests/update.zsh CLONE UPSTREAM
# CLONE must be on a branch that tracks UPSTREAM, and its committed tree must hold these dotfiles. The test
# links ~/.zshrc to CLONE and adds commits to UPSTREAM. UPDATE_FLAGS is passed to dotfiles update.

zmodload zsh/zpty zsh/zselect zsh/datetime || exit 1

clone=${1:?usage: tests/update.zsh CLONE UPSTREAM} upstream=${2:?usage: tests/update.zsh CLONE UPSTREAM}
tmp=$(mktemp -d) || exit 1
export XDG_CACHE_HOME=$tmp/cache
unset DOTFILES_UPDATE_CHECK DOTFILES_UPDATE_INTERVAL GIT_SSH GIT_SSH_COMMAND
state=$XDG_CACHE_HOME/dotfiles/update-check
transcript=""

cleanup() {
  zpty -d shell 2>/dev/null
  [[ -s $tmp/slow.pid ]] && kill $(<$tmp/slow.pid) 2>/dev/null
  git -C $clone remote set-url origin $upstream
  git -C $clone config --unset core.sshCommand 2>/dev/null
  chmod -R u+w $tmp
  rm -rf $tmp
}

fail() {
  print -u2 -r -- "FAIL: $*"
  [[ -n $transcript ]] && print -u2 -r -- "--- transcript ---"$'\n'"${transcript//$'\r'/}"
  cleanup
  exit 1
}

branch=$(git -C $clone symbolic-ref -q --short HEAD) || fail "$clone is not on a branch"
ln -sfn $clone/zsh/zshrc ~/.zshrc || fail "cannot link ~/.zshrc"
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
# The background fetch inherits fd 9 and holds it until it exits, so this returns only after the fetch has finished.
start_waiting() { zsh -ic exit 2>&1 9>&1 | without_zle }
expect_in() { [[ $2 == *"$1"* ]] || fail "expected '$1' in: $2" }
expect_empty() { [[ -z $2 ]] || fail "$1 printed: $2" }

# --- status ---
git -C $clone fetch -q || fail "cannot fetch"
out=$(run 'dotfiles status')
expect_in "0 behind, 0 ahead" $out
expect_in "tree:     clean" $out
advance
git -C $clone fetch -q || fail "cannot fetch"
expect_in "1 behind, 0 ahead" "$(run 'dotfiles status')"

# --- update refuses a diverged branch and a dirty tree ---
"${clone_git[@]}" commit -q --allow-empty -m local || fail "cannot commit"
before=$(clone_head)
expect_in "1 behind, 1 ahead" "$(run 'dotfiles status')"
out=$(run 'dotfiles update; print rc=$?')
expect_in "has diverged from upstream" $out
expect_in "rc=1" $out
[[ $(clone_head) == $before ]] || fail "update moved a diverged branch"
git -C $clone reset -q --hard HEAD~1 || fail "cannot reset"

before=$(clone_head)
print change >>$clone/README.md
expect_in "1 changed file" "$(run 'dotfiles status')"
out=$(run 'dotfiles update; print rc=$?')
expect_in "has uncommitted changes" $out
expect_in "rc=1" $out
[[ $(clone_head) == $before ]] || fail "update moved a dirty tree"
git -C $clone checkout -q -- README.md || fail "cannot restore README.md"

# --- the reminder ---
out=$(DOTFILES_UPDATE_INTERVAL=0 start_waiting)
expect_empty "a start that fetches" $out
[[ $(<$state) == <->" 1" ]] || fail "the background fetch recorded '$(<$state)', expected 1 commit behind"
[[ $(start) == "dotfiles: 1 new commit, run dotfiles update" ]] || fail "no reminder when behind: $(start)"
expect_empty "a start with DOTFILES_UPDATE_CHECK=0" "$(DOTFILES_UPDATE_CHECK=0 start)"
expect_empty "a non-interactive shell" "$(zsh -c 'source ~/.zshrc' 2>&1 | without_zle)"

# A count from the last fetch is checked again, so a pull outside dotfiles update silences the reminder.
git -C $clone merge -q --ff-only '@{upstream}' || fail "cannot pull"
expect_empty "a start after a manual pull" "$(start)"
git -C $clone reset -q --hard HEAD~1 || fail "cannot reset"

# Under the NixOS module, a clone that is behind and due a fetch is left alone.
rm -rf $XDG_CACHE_HOME
expect_empty "a start with dotfiles_install=nix" "$(dotfiles_install=nix DOTFILES_UPDATE_INTERVAL=0 start_waiting)"
[[ ! -e $state ]] || fail "dotfiles_install=nix started a fetch"

# --- the interval ---
rm -rf $XDG_CACHE_HOME
expect_empty "a non-interactive shell" "$(DOTFILES_UPDATE_INTERVAL=0 zsh -c 'source ~/.zshrc' 2>&1 | without_zle)"
[[ ! -e $state ]] || fail "a non-interactive shell started a fetch"
expect_empty "a start with DOTFILES_UPDATE_CHECK=0" "$(DOTFILES_UPDATE_CHECK=0 DOTFILES_UPDATE_INTERVAL=0 start)"
[[ ! -e $state ]] || fail "DOTFILES_UPDATE_CHECK=0 started a fetch"

mkdir -p ${state:h} || fail "cannot create ${state:h}"
print -r -- "$(( EPOCHSECONDS - 600 )) 0" >$state
recent=$(<$state)
DOTFILES_UPDATE_INTERVAL=3600 start_waiting >/dev/null
[[ $(<$state) == $recent ]] || fail "a fetch started within the interval"
print -r -- "$(( EPOCHSECONDS - 7200 )) 0" >$state
DOTFILES_UPDATE_INTERVAL=3600 start_waiting >/dev/null
read -r -A fetched <$state
(( fetched[1] >= EPOCHSECONDS - 60 )) || fail "no fetch after the interval: $fetched"

# --- failures stay quiet ---
set_origin() { git -C $clone remote set-url origin $1 || fail "cannot point origin at $1" }
set_origin $tmp/missing.git
rm -rf $XDG_CACHE_HOME
expect_empty "a start with a missing upstream" "$(DOTFILES_UPDATE_INTERVAL=0 start_waiting)"

# --- the background fetch never runs an askpass program ---
# Without a terminal, git asks GIT_ASKPASS, core.askPass or SSH_ASKPASS for credentials, and ssh asks SSH_ASKPASS
# when DISPLAY is set. The cred remote asks git for credentials, as an HTTPS remote does, and the fake ssh asks
# SSH_ASKPASS unless BatchMode or SSH_ASKPASS_REQUIRE=never forbids it.
mkdir -p $tmp/bin || fail "cannot create $tmp/bin"
print -r -- "#!/bin/sh
touch ${(q)tmp}/askpass-ran
echo secret" >$tmp/bin/askpass
print -r -- "#!/bin/sh
touch ${(q)tmp}/cred-reached
printf 'protocol=https\nhost=example.invalid\n\n' | git credential fill >/dev/null 2>&1
exit 1" >$tmp/bin/git-remote-cred
print -r -- "#!/bin/sh
touch ${(q)tmp}/ssh-reached
case \" \$* \" in *' BatchMode=yes '*) exit 255 ;; esac
[ \"\$SSH_ASKPASS_REQUIRE\" = never ] || \"\$SSH_ASKPASS\" >/dev/null 2>&1
exit 255" >$tmp/bin/ssh
chmod +x $tmp/bin/askpass $tmp/bin/git-remote-cred $tmp/bin/ssh || fail "cannot create the askpass helpers"
for remote reached in cred::upstream cred-reached ssh://example.invalid/repo.git ssh-reached; do
  set_origin $remote
  rm -rf $XDG_CACHE_HOME
  out=$(GIT_ASKPASS=$tmp/bin/askpass SSH_ASKPASS=$tmp/bin/askpass DISPLAY=:0 PATH=$tmp/bin:$PATH \
    DOTFILES_UPDATE_INTERVAL=0 start_waiting)
  expect_empty "a start with $remote" $out
  [[ -e $tmp/$reached ]] || fail "the background fetch never reached $remote"
  [[ ! -e $tmp/askpass-ran ]] || fail "the background fetch to $remote ran an askpass program"
done

# A GIT_SSH wrapper is used, as git itself would.
print -r -- "#!/bin/sh
touch ${(q)tmp}/git-ssh-used
exit 255" >$tmp/bin/git-ssh
chmod +x $tmp/bin/git-ssh || fail "cannot create the GIT_SSH wrapper"
set_origin ssh://example.invalid/repo.git
rm -rf $XDG_CACHE_HOME $tmp/ssh-reached
expect_empty "a start with GIT_SSH" \
  "$(GIT_SSH=$tmp/bin/git-ssh PATH=$tmp/bin:$PATH DOTFILES_UPDATE_INTERVAL=0 start_waiting)"
[[ -e $tmp/git-ssh-used && ! -e $tmp/ssh-reached ]] || fail "the background fetch ignored GIT_SSH"

# GIT_SSH_COMMAND and core.sshCommand take precedence over GIT_SSH, and get BatchMode.
print -r -- "#!/bin/sh
echo \"\$*\" >${(q)tmp}/ssh-command-args
exit 255" >$tmp/bin/ssh-command
chmod +x $tmp/bin/ssh-command || fail "cannot create the ssh command wrapper"
for setting in GIT_SSH_COMMAND core.sshCommand; do
  rm -rf $XDG_CACHE_HOME $tmp/git-ssh-used $tmp/ssh-command-args
  if [[ $setting == core.sshCommand ]]; then
    git -C $clone config core.sshCommand $tmp/bin/ssh-command || fail "cannot set core.sshCommand"
    out=$(GIT_SSH=$tmp/bin/git-ssh DOTFILES_UPDATE_INTERVAL=0 start_waiting)
    git -C $clone config --unset core.sshCommand
  else
    out=$(GIT_SSH_COMMAND=$tmp/bin/ssh-command GIT_SSH=$tmp/bin/git-ssh DOTFILES_UPDATE_INTERVAL=0 start_waiting)
  fi
  expect_empty "a start with $setting and GIT_SSH" $out
  [[ -e $tmp/ssh-command-args && ! -e $tmp/git-ssh-used ]] || fail "the background fetch did not use $setting"
  [[ " $(<$tmp/ssh-command-args) " == *" BatchMode=yes "* ]] ||
    fail "the background fetch ran $setting without BatchMode: $(<$tmp/ssh-command-args)"
done
set_origin $upstream

git -C $clone checkout -q --detach || fail "cannot detach HEAD"
rm -rf $XDG_CACHE_HOME
expect_empty "a start on a detached HEAD" "$(DOTFILES_UPDATE_INTERVAL=0 start)"
[[ ! -e $state ]] || fail "a detached HEAD started a fetch"
expect_in "HEAD is detached" "$(run 'dotfiles update')"
git -C $clone checkout -q $branch || fail "cannot check out $branch"

mkdir -p $tmp/nogit && ln -s ${commands[zsh]} $tmp/nogit/zsh || fail "cannot create a PATH without git"
expect_empty "a start without git" "$(PATH=$tmp/nogit DOTFILES_UPDATE_INTERVAL=0 start)"
expect_in "git is not installed" "$(PATH=$tmp/nogit run 'dotfiles status')"

if (( EUID )); then
  mkdir -p $tmp/readonly && chmod 555 $tmp/readonly || fail "cannot create a read-only cache"
  set_origin cred::upstream
  rm -f $tmp/cred-reached
  expect_empty "a start with a read-only cache" \
    "$(XDG_CACHE_HOME=$tmp/readonly PATH=$tmp/bin:$PATH DOTFILES_UPDATE_INTERVAL=0 start_waiting)"
  [[ ! -e $tmp/cred-reached ]] || fail "a read-only cache started a fetch, which would repeat on every start"
  set_origin $upstream
fi

# --- a due fetch neither blocks the prompt nor prints, and cannot prompt on the terminal ---
export TERM=xterm-256color

# Reads the shell's output until it matches the pattern $1, or fails with $2.
pty_until() {
  until [[ $transcript == ${~1} ]]; do
    (( SECONDS < deadline )) || fail $2
    if zpty -r -t shell chunk; then transcript+=$chunk; else zselect -t 1; fi
  done
}

# Starts an interactive shell on a terminal, with origin at $1 and a fetch due. The shell and its background fetch
# inherit fd 9, so $tmp/fetch-gone appears once both have exited.
pty_start() {
  set_origin $1
  rm -rf $XDG_CACHE_HOME $tmp/fetch-gone
  transcript=""
  started=$EPOCHREALTIME
  exec 9> >(cat >/dev/null; : >$tmp/fetch-gone) || fail "cannot open the exit pipe"
  zpty shell "cd ${(q)tmp} && PATH=${(q)tmp}/bin:\$PATH DOTFILES_UPDATE_INTERVAL=0 zsh -i"
  exec 9>&-
  deadline=$(( SECONDS + 30 ))
  pty_until '*╰─*' "no prompt"
}

# Checks that the shell still answers and printed nothing of its own before.
pty_check() {
  zpty -w shell 'print -r -- zombies=${#${(M)${(f)"$(cat /proc/<->/stat(N) 2>/dev/null)"}:#*\) Z $$ *}} DONE$((40 + 5))'
  pty_until '*DONE45*' "the shell stopped answering"
  clean=${transcript//$'\r'/}
  [[ $clean == *zombies=0* ]] || fail "the background fetch left a zombie"
  for pattern in '*\[<->\] <->*' '*dotfiles*' '*fatal*' '*error*' '*zsh: *'; do
    [[ ${clean%%zombies=*} == ${~pattern} ]] && fail "a start with a due fetch printed $pattern"
  done
}

# Waits for the shell and its background fetch to exit, so a late write to the state file cannot reach the next case.
pty_gone() {
  deadline=$(( SECONDS + 30 ))
  until [[ -e $tmp/fetch-gone ]]; do
    (( SECONDS < deadline )) || fail "the background fetch did not finish"
    zselect -t 10
  done
}

# A hanging upstream: the fetch outlives the shell.
print -r -- "#!/bin/sh
echo \$\$ >${(q)tmp}/slow.pid.new && mv ${(q)tmp}/slow.pid.new ${(q)tmp}/slow.pid
exec sleep 60" >$tmp/bin/git-remote-slow && chmod +x $tmp/bin/git-remote-slow || fail "cannot create the slow remote"
pty_start slow::upstream
elapsed=$(( EPOCHREALTIME - started ))
(( elapsed < 3 )) || fail "the prompt took ${elapsed}s with a hanging upstream"
until [[ -s $tmp/slow.pid ]]; do
  (( SECONDS < deadline )) || fail "the background fetch did not start"
  zselect -t 10
done
zselect -t 50
pty_check
zpty -w shell exit
zselect -t 50
zpty -d shell 2>/dev/null
read -r slow_pid <$tmp/slow.pid
kill -0 $slow_pid 2>/dev/null || fail "the background fetch died with the shell"
kill $slow_pid
rm -f $tmp/slow.pid
pty_gone

# A remote that prompts on /dev/tty, as ssh and credential helpers do: without a terminal it cannot, so it exits.
print -r -- "#!/bin/sh
touch ${(q)tmp}/tty-reached
if { echo PASSWORD-PROMPT >/dev/tty; } 2>/dev/null; then read -r line </dev/tty; fi
touch ${(q)tmp}/tty-done" >$tmp/bin/git-remote-tty &&
  chmod +x $tmp/bin/git-remote-tty || fail "cannot create the tty remote"
pty_start tty::upstream
until [[ -e $tmp/tty-reached ]]; do
  (( SECONDS < deadline )) || fail "the background fetch never reached the tty remote"
  zselect -t 10
done
deadline=$(( SECONDS + 10 ))
while [[ ! -e $tmp/tty-done ]] && (( SECONDS < deadline )); do
  if zpty -r -t shell chunk; then transcript+=$chunk; else zselect -t 10; fi
done
[[ ${transcript//$'\r'/} != *PASSWORD-PROMPT* ]] || fail "the background fetch prompted on the terminal"
[[ -e $tmp/tty-done ]] || fail "the tty remote is still waiting for an answer"
pty_check
zpty -d shell 2>/dev/null
pty_gone
transcript=""
set_origin $upstream

# --- update fast-forwards and reruns the updated installer ---
git clone -q -b $branch $upstream $tmp/work || fail "cannot clone $upstream"
sed -i 's/^main "\$@"$/echo installer-from-update; main "$@"/' $tmp/work/install.sh || fail "cannot change the installer"
git -C $tmp/work -c user.name=test -c user.email=test@localhost commit -q -am "change the installer" ||
  fail "cannot commit the installer change"
git -C $tmp/work push -q origin HEAD:$branch || fail "cannot push"
tip=$(git -C $upstream rev-parse $branch)
rm -rf $XDG_CACHE_HOME
mkdir -p ${state:h} || fail "cannot create ${state:h}"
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

"${clone_git[@]}" commit -q --allow-empty -m local || fail "cannot commit"
expect_in "$branch is 1 commit ahead of upstream" "$(run "dotfiles update $UPDATE_FLAGS")"
git -C $clone reset -q --hard HEAD~1 || fail "cannot reset"

cleanup
print -r -- "ok: dotfiles status, update and the login reminder"

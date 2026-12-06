# The login reminder. It reads the result of the last background fetch and starts a new fetch at most once per
# DOTFILES_UPDATE_INTERVAL seconds. The state file holds "EPOCH-OF-LAST-FETCH COMMITS-BEHIND".

typeset -g dotfiles_update_state=${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/update-check

() {
  emulate -L zsh
  [[ -o interactive && ${DOTFILES_UPDATE_CHECK:-1} != 0 && $dotfiles_install != nix ]] || return 0
  (( ${+commands[git]} )) || return 0
  local dir=${dotfiles_zsh_dir:h} state=$dotfiles_update_state head last=0 behind=0
  # Only a clone on a branch has an upstream to follow. A worktree's .git is a file, so it is skipped too.
  [[ -r $dir/.git/HEAD ]] && read -r head <$dir/.git/HEAD
  [[ $head == "ref: "* ]] || return 0

  [[ -r $state ]] && read -r last behind <$state
  [[ $last == <-> && $behind == <-> ]] || last=0 behind=0
  # The count dates from the last fetch, so recount in case the clone moved since.
  if (( behind )); then
    behind=$(GIT_OPTIONAL_LOCKS=0 git -C $dir rev-list --count 'HEAD..@{upstream}' 2>/dev/null) || behind=0
    (( behind )) || { print -r -- "$last 0" >|$state.$$ && mv -f $state.$$ $state } 2>/dev/null
    (( behind == 1 )) && print -r -- "dotfiles: 1 new commit, run dotfiles update"
    (( behind > 1 )) && print -r -- "dotfiles: $behind new commits, run dotfiles update"
  fi

  zmodload zsh/datetime
  local interval=${DOTFILES_UPDATE_INTERVAL:-86400}
  [[ $interval == <-> ]] || interval=86400
  (( EPOCHSECONDS - last >= interval )) || return 0
  # Without a writable state file every start would fetch, so skip the fetch instead.
  { [[ -d ${state:h} ]] || mkdir -p ${state:h} } 2>/dev/null &&
    { print -r -- "$EPOCHSECONDS $behind" >|$state.$$ && mv -f $state.$$ $state } 2>/dev/null || return 0

  # setsid detaches the fetch from the terminal, so nothing can prompt on it, and &! leaves it out of the job
  # table, so it prints no job messages and outlives the shell. Without a terminal, ssh and git fall back to
  # askpass programs and credential helpers fall back to GUI prompts, so those are turned off too.
  local -a detach=()
  (( ${+commands[setsid]} )) && detach+=(setsid)
  (( ${+commands[timeout]} )) && detach+=(timeout 300)
  GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=true SSH_ASKPASS=true SSH_ASKPASS_REQUIRE=never $detach zsh -fc '
    # Git prefers GIT_SSH_COMMAND, then core.sshCommand, then GIT_SSH, so a GIT_SSH wrapper is kept without
    # BatchMode.
    ssh=${GIT_SSH_COMMAND:-$(git -C $1 config core.sshCommand)}
    [[ -n $ssh || -z $GIT_SSH ]] && export GIT_SSH_COMMAND="${ssh:-ssh} -o BatchMode=yes"
    git -C $1 -c credential.interactive=never fetch -q
    behind=$(git -C $1 rev-list --count "HEAD..@{upstream}") || behind=0
    print -r -- "$2 $behind" >|$3.$$ && mv -f $3.$$ $3
  ' dotfiles-fetch $dir $EPOCHSECONDS $state </dev/null >/dev/null 2>&1 &!
}

# Two-line git-aware prompt. Earlier prompts collapse to ❯ once their command runs.
# When the first line does not fit the terminal, a narrow variant drops the user and the joining words,
# abbreviates the parent folders and shortens the branch. PROMPT_VARIANT=full or narrow picks one.
# TRUNCATE_PROMPT=1 shortens the path, SHOW_CMD_TIME=0 and SHOW_CLOCK=0 hide right-side parts,
# CMD_TIME_THRESHOLD sets the shortest duration shown, in seconds.

setopt PROMPT_SUBST
zmodload zsh/datetime
autoload -Uz add-zsh-hook add-zle-hook-widget

# Prints branch|dirty|remote from one git call, or nothing outside a work tree.
__git_prompt_info() {
  local output
  output=$(GIT_OPTIONAL_LOCKS=0 git status --porcelain=v2 --branch 2>/dev/null) || return

  local branch="" ahead=0 behind=0 dirty="" line ab
  while IFS= read -r line; do
    case $line in
      "# branch.head "*)
        branch=${line#\# branch.head }
        [[ $branch == "(detached)" ]] && branch=detached
        ;;
      "# branch.ab "*)
        ab=${line#\# branch.ab }
        ahead=${${ab%% *}#+}
        behind=${${ab##* }#-}
        ;;
      [^#]*)
        dirty="*"
        ;;
    esac
  done <<<"$output"

  [[ -z $branch ]] && return

  local remote=""
  (( ahead > 0 )) && remote+="⇡"
  (( behind > 0 )) && remote+="⇣"
  print -r -- "${branch}|${dirty}|${remote}"
}

# PWD with the home directory as ~. A plain prefix match would turn /home/user2 into ~2.
__home_path() {
  if [[ $PWD == "$HOME" || $PWD == "$HOME"/* ]]; then
    print -r -- "~${PWD#"$HOME"}"
  else
    print -r -- $PWD
  fi
}

__truncate_path() {
  local dir=$(__home_path)
  if [[ ${TRUNCATE_PROMPT:-0} != 1 ]]; then
    print -r -- $dir
    return
  fi

  local -a parts=("${(@s:/:)dir}")
  if (( ${#parts} > 3 )); then
    if [[ ${parts[1]} == "~" ]]; then
      print -r -- "~/…/${parts[-2]}/${parts[-1]}"
    else
      print -r -- "/…/${parts[-2]}/${parts[-1]}"
    fi
  else
    print -r -- $dir
  fi
}

__prompt_preexec() {
  __prompt_cmd_start=$EPOCHREALTIME
}

__prompt_precmd() {
  if [[ -n $__prompt_cmd_start ]]; then
    __prompt_cmd_elapsed=$(( EPOCHREALTIME - __prompt_cmd_start ))
    unset __prompt_cmd_start
  else
    __prompt_cmd_elapsed=0
  fi
}

__build_rprompt() {
  local reset='%f%b' cyan='%F{cyan}' gray='%F{240}'
  local -a parts=()

  local elapsed=${__prompt_cmd_elapsed:-0}
  if (( ${SHOW_CMD_TIME:-1} == 1 && elapsed >= ${CMD_TIME_THRESHOLD:-1} )); then
    if (( elapsed >= 60 )); then
      local -i whole=$elapsed
      parts+=("${gray}$(( whole / 60 ))m$(( whole % 60 ))s${reset}")
    else
      parts+=("${gray}$(printf '%.1f' $elapsed)s${reset}")
    fi
  fi

  (( ${SHOW_CLOCK:-1} == 1 )) && parts+=("${cyan}%T${reset}")

  RPROMPT="${(j:  :)parts}"
}

__prompt_char() {
  if (( $1 == 0 )); then
    print -r -- '%F{green}❯%f%b'
  else
    print -r -- '%F{red}❯%f%b'
  fi
}

# Shortens each parent folder to its first letter, keeping a leading dot, and keeps the current folder whole.
# More than four parents collapse to a count, as in ~/…5/dir.
__narrow_path() {
  local dir=$(__home_path)
  local -a parts=("${(@s:/:)dir}")
  if (( ${#parts} <= 2 )); then
    print -r -- $dir
    return
  fi

  local -a parents=("${(@)parts[2,-2]}")
  local short="" part
  if (( ${#parents} > 4 )); then
    short="/…${#parents}"
  else
    for part in "${parents[@]}"; do
      if [[ $part == .* ]]; then
        short+="/${part[1,2]}"
      else
        short+="/${part[1]}"
      fi
    done
  fi
  print -r -- "${parts[1]}${short}/${parts[-1]}"
}

# Cuts the middle out of $1 so it is at most $2 characters. Branch names tend to differ at the end.
__shorten_middle() {
  local text=$1 max=$2
  if (( ${#text} <= max )); then
    print -r -- $text
    return
  fi
  local -i head=$(( (max - 1) / 2 ))
  local -i tail=$(( max - 1 - head ))
  print -r -- "${text[1,head]}…${text[-tail,-1]}"
}

# Collects the slow parts once per prompt. __render_prompt builds PROMPT from them, also on a resize.
__build_prompt() {
  __prompt_last_status=$?
  __prompt_git_branch="" __prompt_git_dirty="" __prompt_git_remote=""
  local git_data=$(__git_prompt_info)
  [[ -n $git_data ]] && IFS='|' read -r __prompt_git_branch __prompt_git_dirty __prompt_git_remote <<<"$git_data"
  __render_prompt
}

__render_prompt() {
  local reset='%f%b' cyan='%F{cyan}' blue='%F{blue}' green='%F{green}' yellow='%F{yellow}' gray='%F{240}'
  local branch=$__prompt_git_branch dirty=$__prompt_git_dirty remote=$__prompt_git_remote
  local dir user_host=${(%):-%n@%m}

  # The git part after the branch name: the dirty mark and, if any, a space and the remote arrows.
  local -i git_tail=$(( ${#dirty} + ${#remote} + (${#remote} > 0) ))

  local variant=${PROMPT_VARIANT:-auto}
  [[ $variant == narrow ]] || dir=$(__truncate_path)
  if [[ $variant != (full|narrow) ]]; then
    # A terminal that reports no width gets the full prompt. Filling the last column would wrap the line.
    local -i full_width=$(( 3 + ${#user_host} + 4 + ${#dir} ))
    [[ -n $branch ]] && full_width+=$(( 4 + ${#branch} + git_tail ))
    if (( ${COLUMNS:-0} > 0 && full_width >= COLUMNS )); then
      variant=narrow
    else
      variant=full
    fi
  fi

  local who='%n@%m' sep_in=" ${gray}in${reset} " sep_on=" ${gray}on${reset} "
  if [[ $variant == narrow ]]; then
    who='%m' dir=$(__narrow_path) sep_in=" " sep_on=" "
    # Without a known width the branch stays whole.
    if [[ -n $branch ]] && (( ${COLUMNS:-0} > 0 )); then
      local host=${(%):-%m}
      local -i room=$(( ${COLUMNS:-0} - 1 - (3 + ${#host} + 1 + ${#dir} + 1 + git_tail) ))
      (( room < 12 )) && room=12
      branch=$(__shorten_middle "$branch" $room)
    fi
  fi

  # PROMPT names these variables instead of embedding them, so PROMPT_SUBST never evaluates a crafted
  # directory or branch name. Doubling % keeps prompt escapes in them literal.
  typeset -g __prompt_dir=${dir//\%/%%} __prompt_branch=${branch//\%/%%}

  local git_info=""
  if [[ -n $branch ]]; then
    local color=$green
    [[ -n $dirty ]] && color=$yellow
    git_info="${sep_on}${color}"'${__prompt_branch}'"${dirty}${reset}"
    [[ -n $remote ]] && git_info+=" ${cyan}${remote}${reset}"
  fi

  PROMPT="
${gray}╭─${reset} ${cyan}${who}${reset}${sep_in}${blue}"'${__prompt_dir}'"${reset}${git_info}
${gray}╰─${reset}$(__prompt_char $__prompt_last_status) "
}

__prompt_line_finish() {
  PROMPT="$(__prompt_char ${__prompt_last_status:-0}) "
  RPROMPT=""
  zle reset-prompt
}

# Redraws the prompt being edited for the new width, from the parts __build_prompt collected.
# A non-zero return would interrupt the shell.
TRAPWINCH() {
  if zle; then
    __render_prompt
    zle reset-prompt
  fi
  return 0
}

add-zle-hook-widget zle-line-finish __prompt_line_finish
add-zsh-hook preexec __prompt_preexec
add-zsh-hook precmd __prompt_precmd
add-zsh-hook precmd __build_prompt
add-zsh-hook precmd __build_rprompt

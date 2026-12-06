# Two-line git-aware prompt. Earlier prompts collapse to ❯ once their command runs.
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

__truncate_path() {
  local dir=${PWD/#$HOME/\~}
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

__build_prompt() {
  local exit_code=$?
  local reset='%f%b' cyan='%F{cyan}' blue='%F{blue}' green='%F{green}' yellow='%F{yellow}' gray='%F{240}'

  # PROMPT names these variables instead of embedding them, so PROMPT_SUBST never evaluates a crafted
  # directory or branch name. Doubling % keeps prompt escapes in them literal.
  typeset -g __prompt_dir=${$(__truncate_path)//\%/%%} __prompt_branch=""

  local git_info="" git_data=$(__git_prompt_info)
  if [[ -n $git_data ]]; then
    local branch dirty remote
    IFS='|' read -r branch dirty remote <<<"$git_data"
    __prompt_branch=${branch//\%/%%}
    local color=$green
    [[ -n $dirty ]] && color=$yellow
    git_info=" ${gray}on${reset} ${color}"'${__prompt_branch}'"${dirty}${reset}"
    [[ -n $remote ]] && git_info+=" ${cyan}${remote}${reset}"
  fi

  __prompt_last_status=$exit_code
  PROMPT="
${gray}╭─${reset} ${cyan}%n@%m${reset} ${gray}in${reset} ${blue}"'${__prompt_dir}'"${reset}${git_info}
${gray}╰─${reset}$(__prompt_char $exit_code) "
}

__prompt_line_finish() {
  PROMPT="$(__prompt_char ${__prompt_last_status:-0}) "
  RPROMPT=""
  zle reset-prompt
}

add-zle-hook-widget zle-line-finish __prompt_line_finish
add-zsh-hook preexec __prompt_preexec
add-zsh-hook precmd __prompt_precmd
add-zsh-hook precmd __build_prompt
add-zsh-hook precmd __build_rprompt

#!/usr/bin/env zsh
# Times the prompt functions outside a repository, in a clean one and in a dirty one, then the narrow prompt
# in a terminal too small for the full one, then an interactive start.
# __render_prompt alone is what a terminal resize costs.
# Usage: scripts/benchmark-prompt.zsh [samples]

zmodload zsh/datetime zsh/mathfunc

samples=${1:-100}
[[ $samples == <1-> ]] || { print -u2 "usage: $0 [samples]"; exit 2 }
root=${0:A:h:h}
source $root/zsh/prompt.zsh

# Prints the mean, standard deviation, minimum and maximum of running "$@" $samples times, in milliseconds.
measure() {
  local -a ms
  local i start sum=0.0 sq=0.0 t mean min max
  for i in {1..$samples}; do
    start=$EPOCHREALTIME
    "$@" >/dev/null 2>&1
    ms+=($(( (EPOCHREALTIME - start) * 1000 )))
  done
  min=$ms[1] max=$ms[1]
  for t in $ms; do
    (( sum += t, min = t < min ? t : min, max = t > max ? t : max ))
  done
  mean=$(( sum / samples ))
  for t in $ms; do (( sq += (t - mean) ** 2 )); done
  printf '%-18s mean %7.2f ms  sd %6.2f  min %7.2f  max %7.2f\n' $1 $mean $(( sqrt(sq / samples) )) $min $max
}

scenario() {
  print -r -- "== $1"
  measure __git_prompt_info
  measure __build_prompt
  measure __render_prompt
  measure __build_rprompt
}

tmp=$(mktemp -d) || exit 1
trap 'rm -rf $tmp' EXIT

# Wide enough for the full prompt in every scenario but the narrow one.
COLUMNS=500
cd $tmp && scenario "outside a repository"
git init -q $tmp/repo && cd $tmp/repo && scenario "clean repository"
print new >untracked && scenario "dirty repository"
git init -q -b revert-70-claude/bws-secrets-68 $tmp/a/b/narrow && cd $tmp/a/b/narrow
COLUMNS=50 scenario "narrow prompt, 50 columns"

print -r -- "== interactive start with the current ~/.zshrc"
start_shell() { zsh -i -c exit </dev/null }
measure start_shell

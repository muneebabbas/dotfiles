# Sourced inside the shell under test. Prints the first line of the prompt as the terminal shows it, without colours,
# between markers tagged with $prompt_tag. The markers are computed, so the echoed command line never matches them.
# Accepting the line collapsed PROMPT to ❯, so render it again from what the last prompt collected.
() {
  setopt local_options extended_glob
  __render_prompt
  local -a lines=(${(f)${(%%)PROMPT}})
  print -r -- "PL$((40 + 5))-${prompt_tag}:${lines[1]//$'\e'\[[0-9;]#m/}:END$((40 + 5))"
}

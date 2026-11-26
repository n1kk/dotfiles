# interactive multi select list
#
# shared rather than living inside one tool: pruning worktrees needs it, and
# anything else that has to ask "which of these" will want the same thing
#
# keys are read a byte at a time with echo off, so a terminal is needed on
# both stdin and stdout - select_many returns 2 when there is not one, and the
# caller falls back to whatever it did before
#
# cancel is q rather than escape: telling a bare escape from the start of an
# arrow key needs a sub second read timeout, and the bash that ships with
# macOS rejects a fractional -t

[ -n "${SELECT_SH_LOADED:-}" ] && return 0
SELECT_SH_LOADED=1

# set by select_many: the indices that were ticked, space separated
SELECT_PICKED=""

# select_many <title> <item>...
#
# pre-tick rows by setting SELECT_MARKS to a space separated 0/1 per item, so
# a caller can offer its own answer as the starting point instead of an empty
# list. returns 1 if cancelled, 2 if there is no terminal to do it on.
select_many() {
  [ -t 0 ] && [ -t 1 ] || return 2

  local title="$1"
  shift
  local -a items=( "$@" )
  local n=${#items[@]}
  SELECT_PICKED=""
  [ "$n" -gt 0 ] || return 0

  local -a marks=()
  local i m
  for (( i = 0; i < n; i++ )); do marks[i]=0; done
  if [ -n "${SELECT_MARKS:-}" ]; then
    i=0
    for m in $SELECT_MARKS; do
      [ "$i" -lt "$n" ] && marks[i]="$m"
      i=$(( i + 1 ))
    done
  fi

  local rows height cur=0 top=0 drawn=0 key seq saved box line
  height=$(tput lines 2>/dev/null) || height=24
  [ "${height:-0}" -gt 0 ] 2>/dev/null || height=24
  rows=$(( height - 4 ))
  [ "$rows" -lt 3 ] && rows=3
  [ "$rows" -gt "$n" ] && rows=$n

  saved=$(stty -g)
  # isig is left alone on purpose so ctrl-c still interrupts
  stty -echo -icanon
  printf '\033[?25l'
  trap 'stty "$saved"; printf "\033[?25h\n"; exit 130' INT TERM

  while :; do
    # erase the block by counting back up from the cursor, so a long list does
    # not scroll the screen away between redraws
    [ "$drawn" -gt 0 ] && printf '\033[%dA\033[J' "$drawn"
    drawn=0

    printf '%s\n' "$title"
    drawn=$(( drawn + 1 ))

    for (( i = top; i < top + rows && i < n; i++ )); do
      [ "${marks[i]}" -eq 1 ] && box="[x]" || box="[ ]"
      line=$(printf ' %s %s' "$box" "${items[i]}")
      if [ "$i" -eq "$cur" ]; then
        printf '\033[7m%s\033[0m\n' "$line"
      else
        printf '%s\n' "$line"
      fi
      drawn=$(( drawn + 1 ))
    done

    printf ' up/down move  space toggle  a all  enter confirm  q cancel\n'
    drawn=$(( drawn + 1 ))

    IFS= read -rsn1 key
    case "$key" in
      '')  break ;;                       # enter
      ' ') [ "${marks[cur]}" -eq 1 ] && marks[cur]=0 || marks[cur]=1 ;;
      k)   cur=$(( cur > 0 ? cur - 1 : cur )) ;;
      j)   cur=$(( cur < n - 1 ? cur + 1 : cur )) ;;
      q|Q) stty "$saved"; printf '\033[?25h'; trap - INT TERM; return 1 ;;
      a|A)
        # all on unless everything already is, then all off
        m=1
        for (( i = 0; i < n; i++ )); do [ "${marks[i]}" -eq 0 ] && m=1 && break; m=0; done
        for (( i = 0; i < n; i++ )); do marks[i]=$m; done ;;
      $'\033')
        IFS= read -rsn2 seq
        case "$seq" in
          '[A') cur=$(( cur > 0 ? cur - 1 : cur )) ;;
          '[B') cur=$(( cur < n - 1 ? cur + 1 : cur )) ;;
        esac ;;
    esac

    # keep the cursor inside the window
    [ "$cur" -lt "$top" ] && top=$cur
    [ "$cur" -ge $(( top + rows )) ] && top=$(( cur - rows + 1 ))
  done

  stty "$saved"
  printf '\033[?25h'
  trap - INT TERM

  for (( i = 0; i < n; i++ )); do
    [ "${marks[i]}" -eq 1 ] && SELECT_PICKED="$SELECT_PICKED$i "
  done
  SELECT_PICKED="${SELECT_PICKED% }"
  return 0
}

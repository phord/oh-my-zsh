
function prompt_color() {
  # parse colors from arg: +fg bg
  if [[ "$#" -eq 0 ]]; then
    echo '%{$reset_color%}'
    return
  fi

  local bold_str='no_bold'
  if [[ "$1" = \+* ]]; then
    bold_str='bold'
    1="${1:1}"
  fi

  # special case if $1 has a space, it's "fg bg", otherwise, $2 is bg
  if [[ "$1" = *' '* ]]; then
    local fg_color="${1%% *}"
    local bg_color="${1##* }"
  else
    local fg_color="$1"
  fi

  # build color string
  local color_str=''
  color_str+='%{$fg_'${bold_str}'['${fg_color}']%}'
  if [[ -n "${bg_color}" ]]; then
    color_str+='%{$bg['${bg_color}']%}'
  fi
  echo "$color_str"
}

function prompt_piece() {
  local color=$(prompt_color "$1")
  local reset=$(prompt_color)
  local content="$2"
  echo "$color$content$reset"
}

zmodload zsh/datetime zsh/stat zsh/system zsh/zselect 2>/dev/null
autoload -Uz add-zsh-hook

# Tear down any background watchers from a previous `source ~/.zshrc`
(( ${+functions[_phord_stop_shimmer]} )) && _phord_stop_shimmer
(( ${+functions[_phord_git_cancel_async]} )) && _phord_git_cancel_async
(( ${+functions[_phord_stop_tick]} )) && _phord_stop_tick
# Drop the old crash-prone TMOUT=1/TRAPALRM timer if an older theme set it
(( ${+functions[TRAPALRM]} )) && unfunction TRAPALRM
unset TMOUT

# git theming (defined before prompt/git initialization)
ZSH_THEME_GIT_PROMPT_PREFIX="%{$fg_bold[blue]%}(%{$fg_no_bold[red]%}"
ZSH_THEME_GIT_PROMPT_SUFFIX="%{$reset_color$fg_bold[blue]%})"
ZSH_THEME_GIT_PROMPT_STATE_PREFIX="%{$fg_bold[blue]%}|%{$fg_bold[magenta]%}"
ZSH_THEME_GIT_PROMPT_STATE_SUFFIX="%{$fg_no_bold[red]%}"
ZSH_THEME_GIT_PROMPT_CLEAN=""
ZSH_THEME_GIT_PROMPT_STAGED="%{$fg_bold[green]%}"
ZSH_THEME_GIT_PROMPT_DIRTY="%{$fg_bold[yellow]%}"
ZSH_THEME_GIT_PROMPT_UNTRACKED="%{$fg_no_bold[red]%}"
ZSH_THEME_GIT_PROMPT_CONFLICT="%{$fg_bold[yellow]$bg[red]%}"
ZSH_THEME_GIT_PROMPT_TIMEOUT="%{$fg_bold[yellow]%}??"

# git theming -- testing
false && {
  ZSH_THEME_GIT_PROMPT_PREFIX="-PREFIX-"
  ZSH_THEME_GIT_PROMPT_SUFFIX="-SUFFIX"
  ZSH_THEME_GIT_PROMPT_CLEAN="-CLEAN"
  ZSH_THEME_GIT_PROMPT_DIRTY="-DIRTY"
  ZSH_THEME_GIT_PROMPT_TIMEOUT="-TIMEOUT"
}

# ---------------------------------------------------------------------------
# Safe prompt redraw helper (avoids clobbering completion menus or Ctrl-R)
# ---------------------------------------------------------------------------
function _phord_safe_reset_prompt() {
  zle || return 0
  [[ -z "$CONTEXT" || "$CONTEXT" == start ]] || return 0
  [[ "$KEYMAP" == menuselect ]] && return 0
  [[ "$WIDGET" == (*isearch*|*complete*) ]] && return 0
  (( ${PENDING:-0} > 0 )) && return 0
  zle .reset-prompt
  zle -R
}

# ---------------------------------------------------------------------------
# Smooth burst-mode blue shimmer for user@host on dev-phord3 (via zle -F)
# ---------------------------------------------------------------------------
typeset -gi _PHORD_SHIMMER_ACTIVE=0
typeset -gi _PHORD_SHIMMER_POS=-999
typeset -gi _PHORD_SHIMMER_FD=0
typeset -gi _PHORD_SHIMMER_PID=0
typeset -gi _PHORD_SHIMMER_REST_CS=150   # 1.5s rest between sweeps
typeset -gi _PHORD_SHIMMER_FRAME_CS=5    # 50ms per frame (~20 fps) during sweep
typeset -g  _PHORD_HOST_COLOR=''
typeset -g  _PHORD_USERHOST=''

typeset -ga _PHORD_SHIMMER_WAVE_TRUECOLOR=(
  '#2f74f0' '#3b82f6' '#60a5fa' '#93c5fd' '#e0f2fe' '#93c5fd' '#60a5fa' '#3b82f6' '#2f74f0'
)
typeset -g  _PHORD_SHIMMER_BASE_TRUECOLOR='#2563eb'

typeset -ga _PHORD_SHIMMER_WAVE_256=(
  33 39 75 117 195 117 75 39 33
)
typeset -g  _PHORD_SHIMMER_BASE_256='27'

function _phord_update_shimmer() {
  local -a wave
  local base
  if [[ "$COLORTERM" == (truecolor|24bit) ]]; then
    wave=("${_PHORD_SHIMMER_WAVE_TRUECOLOR[@]}")
    base="$_PHORD_SHIMMER_BASE_TRUECOLOR"
  else
    wave=("${_PHORD_SHIMMER_WAVE_256[@]}")
    base="$_PHORD_SHIMMER_BASE_256"
  fi

  local wave_len=${#wave}
  local half=$(( (wave_len + 1) / 2 ))
  local text="${USERNAME}@${HOST%%.*}"
  local out='%B'
  local prev_color='' color ch
  local i offset

  if (( _PHORD_SHIMMER_POS < -half )); then
    out+="%F{${base}}${text:gs/%/%%}%f%b"
    _PHORD_USERHOST="$out"
    return
  fi

  for (( i = 1; i <= ${#text}; i++ )); do
    offset=$(( i - _PHORD_SHIMMER_POS + half ))
    if (( offset >= 1 && offset <= wave_len )); then
      color="${wave[offset]}"
    else
      color="$base"
    fi
    if [[ "$color" != "$prev_color" ]]; then
      out+="%F{${color}}"
      prev_color="$color"
    fi
    ch="${text[i]}"
    out+="${ch//\%/%%}"
  done

  out+='%f%b'
  _PHORD_USERHOST="$out"
}

function _phord_stop_shimmer() {
  if (( _PHORD_SHIMMER_FD > 0 )); then
    zle -F "$_PHORD_SHIMMER_FD" 2>/dev/null
    { exec {_PHORD_SHIMMER_FD}<&- } 2>/dev/null
    _PHORD_SHIMMER_FD=0
  fi
  if (( _PHORD_SHIMMER_PID > 0 )); then
    kill -TERM "$_PHORD_SHIMMER_PID" 2>/dev/null
    _PHORD_SHIMMER_PID=0
  fi
  _PHORD_SHIMMER_POS=-999
}

function _phord_shimmer_callback() {
  emulate -L zsh
  local fd=$1 err=$2
  if [[ -n "$err" && "$err" != "hup" ]]; then
    _phord_stop_shimmer
    return
  fi

  local line last_msg=''
  if ! IFS= read -r -u "$fd" line; then
    _phord_stop_shimmer
    return
  fi
  last_msg="$line"

  # Coalesce any buffered ticks (e.g. accumulated while a foreground command ran)
  while zselect -r "$fd" -t 0 2>/dev/null; do
    IFS= read -r -u "$fd" line || { _phord_stop_shimmer; return; }
    last_msg="$line"
  done

  local text="${USERNAME}@${HOST%%.*}"
  local text_len=${#text}
  local wave_len=${#_PHORD_SHIMMER_WAVE_TRUECOLOR}
  local half=$(( (wave_len + 1) / 2 ))

  if [[ "$last_msg" == "rest" ]]; then
    _PHORD_SHIMMER_POS=-999
  elif [[ "$last_msg" == "start" ]]; then
    _PHORD_SHIMMER_POS=$(( 1 - half ))
  else
    if (( _PHORD_SHIMMER_POS < 1 - half )); then
      _PHORD_SHIMMER_POS=$(( 1 - half ))
    else
      (( _PHORD_SHIMMER_POS++ ))
      if (( _PHORD_SHIMMER_POS > text_len + half )); then
        _PHORD_SHIMMER_POS=-999
      fi
    fi
  fi

  _phord_update_shimmer
  _phord_safe_reset_prompt
}

function _phord_start_shimmer() {
  _phord_stop_shimmer
  [[ -o interactive ]] || return 0

  local text="${USERNAME}@${HOST%%.*}"
  local text_len=${#text}
  local wave_len=${#_PHORD_SHIMMER_WAVE_TRUECOLOR}
  local steps=$(( text_len + wave_len ))
  local rest_cs=$_PHORD_SHIMMER_REST_CS
  local frame_cs=$_PHORD_SHIMMER_FRAME_CS
  local parent_pid=${sysparams[pid]:-$$}

  exec {_PHORD_SHIMMER_FD}< <(
    unset TMOUT
    zmodload zsh/system zsh/zselect 2>/dev/null || exit 0
    builtin print -r -- "${sysparams[pid]}" || exit 0
    zselect -t 60
    while kill -0 "$parent_pid" 2>/dev/null; do
      builtin print -r -- "start" || exit 0
      zselect -t "$frame_cs"
      repeat "$steps"; do
        builtin print -r -- "step" || exit 0
        zselect -t "$frame_cs"
      done
      builtin print -r -- "rest" || exit 0
      zselect -t "$rest_cs"
    done
  )

  IFS= read -r -u "$_PHORD_SHIMMER_FD" _PHORD_SHIMMER_PID 2>/dev/null
  zle -F "$_PHORD_SHIMMER_FD" _phord_shimmer_callback
}

# ---------------------------------------------------------------------------
# Async git_prompt_info: instant "(branch??)" + 10s poll + HEAD/index/CWD watch
# ---------------------------------------------------------------------------
typeset -gi _PHORD_GIT_FD=0
typeset -gi _PHORD_GIT_PID=0
typeset -gi _PHORD_GIT_LAST_DONE=0
typeset -gi _PHORD_GIT_REFRESH_INTERVAL=10
typeset -gi _PHORD_CMD_RAN=0
typeset -g  _PHORD_GIT_INFO=''
typeset -g  _PHORD_GIT_FINGERPRINT=''
typeset -g  _PHORD_GIT_CUR_GITDIR=''

function _phord_stat_sig() {
  local -A st
  if zstat -H st -- "$1" 2>/dev/null; then
    REPLY="${st[mtime]}:${st[size]}"
  else
    REPLY="-"
  fi
}

function _phord_find_git_dirs() {
  REPLY_GITDIR=''
  REPLY_COMMONDIR=''
  REPLY_HEAD=''

  local d="$PWD" gitpath='' line commondir
  if [[ -n "$GIT_DIR" && -e "$GIT_DIR/HEAD" ]]; then
    REPLY_GITDIR="$GIT_DIR"
  else
    while true; do
      if [[ -e "$d/.git" ]]; then
        gitpath="$d/.git"
        break
      fi
      [[ "$d" == "/" || -z "$d" ]] && return 1
      d="${d:h}"
    done

    if [[ -d "$gitpath" ]]; then
      REPLY_GITDIR="$gitpath"
    elif [[ -f "$gitpath" ]]; then
      IFS= read -r line < "$gitpath" 2>/dev/null || return 1
      [[ "$line" == "gitdir: "* ]] || return 1
      line="${line#gitdir: }"
      if [[ "$line" == /* ]]; then
        REPLY_GITDIR="$line"
      else
        REPLY_GITDIR="$d/$line"
      fi
    else
      return 1
    fi
  fi

  [[ -r "$REPLY_GITDIR/HEAD" ]] || return 1
  IFS= read -r REPLY_HEAD < "$REPLY_GITDIR/HEAD" 2>/dev/null || return 1

  REPLY_COMMONDIR="$REPLY_GITDIR"
  if [[ -r "$REPLY_GITDIR/commondir" ]]; then
    IFS= read -r commondir < "$REPLY_GITDIR/commondir" 2>/dev/null
    if [[ -n "$commondir" ]]; then
      if [[ "$commondir" == /* ]]; then
        REPLY_COMMONDIR="$commondir"
      else
        REPLY_COMMONDIR="$REPLY_GITDIR/$commondir"
      fi
    fi
  fi
  return 0
}

function _phord_compute_git_fingerprint() {
  local REPLY_GITDIR REPLY_COMMONDIR REPLY_HEAD
  _phord_stat_sig "$PWD"
  local fp="pwd=${PWD}|pwd_st=${REPLY}"

  if _phord_find_git_dirs; then
    local head_st idx_st ref_st cref_st pack_st extra='' relref
    _phord_stat_sig "$REPLY_GITDIR/HEAD"; head_st="$REPLY"
    _phord_stat_sig "$REPLY_GITDIR/index"; idx_st="$REPLY"
    _phord_stat_sig "$REPLY_COMMONDIR/packed-refs"; pack_st="$REPLY"
    ref_st="-"; cref_st="-"
    if [[ "$REPLY_HEAD" == "ref: "* ]]; then
      relref="${REPLY_HEAD#ref: }"
      _phord_stat_sig "$REPLY_GITDIR/$relref"; ref_st="$REPLY"
      _phord_stat_sig "$REPLY_COMMONDIR/$relref"; cref_st="$REPLY"
    fi
    local REPLY_GIT_STATE REPLY_GIT_BRANCH_OVERRIDE
    (( ${+functions[_omz_git_read_state]} )) && _omz_git_read_state "$REPLY_GITDIR"
    fp+="|gd=${REPLY_GITDIR}|h=${REPLY_HEAD}|hs=${head_st}|is=${idx_st}|rs=${ref_st}|crs=${cref_st}|ps=${pack_st}|st=${REPLY_GIT_STATE}|bo=${REPLY_GIT_BRANCH_OVERRIDE}"
  fi

  REPLY="$fp"
}

function _phord_git_cancel_async() {
  if (( _PHORD_GIT_FD > 0 )); then
    zle -F "$_PHORD_GIT_FD" 2>/dev/null
    { exec {_PHORD_GIT_FD}<&- } 2>/dev/null
    _PHORD_GIT_FD=0
  fi
  if (( _PHORD_GIT_PID > 0 )); then
    pkill -TERM -P "$_PHORD_GIT_PID" 2>/dev/null
    kill -TERM "$_PHORD_GIT_PID" 2>/dev/null
    _PHORD_GIT_PID=0
  fi
}

function _phord_git_async_callback() {
  emulate -L zsh
  local fd=$1 err=$2
  local output=''

  if [[ -z "$err" || "$err" == "hup" ]]; then
    IFS= read -r -u "$fd" -d '' output
  fi

  zle -F "$fd" 2>/dev/null
  { exec {fd}<&- } 2>/dev/null

  if (( fd == _PHORD_GIT_FD )); then
    _PHORD_GIT_FD=0
    _PHORD_GIT_PID=0
    _PHORD_GIT_LAST_DONE=$EPOCHSECONDS
    output="${output%$'\n'}"
    if [[ "$_PHORD_GIT_INFO" != "$output" ]]; then
      _PHORD_GIT_INFO="$output"
      _phord_safe_reset_prompt
    fi
  fi
}

function _phord_git_start_async() {
  local REPLY_GITDIR REPLY_COMMONDIR REPLY_HEAD
  _phord_git_cancel_async

  _phord_compute_git_fingerprint
  _PHORD_GIT_FINGERPRINT="$REPLY"

  if ! _phord_find_git_dirs; then
    _PHORD_GIT_CUR_GITDIR=''
    if [[ -n "$_PHORD_GIT_INFO" ]]; then
      _PHORD_GIT_INFO=''
      _phord_safe_reset_prompt
    fi
    return 0
  fi

  local prev_gitdir="$_PHORD_GIT_CUR_GITDIR"
  _PHORD_GIT_CUR_GITDIR="$REPLY_GITDIR"

  # Show "(branch??)" immediately only when entering a repo for the first time.
  # On subsequent refreshes in the same repo, keep the existing status visible
  # until the async worker returns the updated status.
  if [[ "$REPLY_GITDIR" != "$prev_gitdir" ]]; then
    local ref state_str="" REPLY_GIT_STATE="" REPLY_GIT_BRANCH_OVERRIDE=""
    (( ${+functions[_omz_git_read_state]} )) && _omz_git_read_state "$REPLY_GITDIR"
    if [[ -n "$REPLY_GIT_BRANCH_OVERRIDE" ]]; then
      ref="$REPLY_GIT_BRANCH_OVERRIDE"
    elif [[ "$REPLY_HEAD" == "ref: "* ]]; then
      ref="${REPLY_HEAD#ref: }"
      ref="${ref#refs/heads/}"
      ref="${ref#remotes/}"
    else
      ref="${REPLY_HEAD[1,7]}"
    fi
    if [[ -n "$REPLY_GIT_STATE" ]]; then
      state_str="${ZSH_THEME_GIT_PROMPT_STATE_PREFIX}${REPLY_GIT_STATE:gs/%/%%}${ZSH_THEME_GIT_PROMPT_STATE_SUFFIX}"
    fi
    _PHORD_GIT_INFO="${ZSH_THEME_GIT_PROMPT_PREFIX}${ref:gs/%/%%}${state_str}${ZSH_THEME_GIT_PROMPT_TIMEOUT}${ZSH_THEME_GIT_PROMPT_SUFFIX}"
    _phord_safe_reset_prompt
  fi

  exec {_PHORD_GIT_FD}< <(
    unset TMOUT
    zmodload zsh/system 2>/dev/null
    builtin print -r -- "${sysparams[pid]:-$$}"
    _omz_git_prompt_info
  )

  IFS= read -r -u "$_PHORD_GIT_FD" _PHORD_GIT_PID 2>/dev/null
  if [[ -o interactive ]]; then
    zle -F "$_PHORD_GIT_FD" _phord_git_async_callback
  fi
}

# ---------------------------------------------------------------------------
# 1-second ticker (via zle -F): redraw clock, poll git fingerprint
# ---------------------------------------------------------------------------
typeset -gi _PHORD_TICK_FD=0
typeset -gi _PHORD_TICK_PID=0

function _phord_stop_tick() {
  if (( _PHORD_TICK_FD > 0 )); then
    zle -F "$_PHORD_TICK_FD" 2>/dev/null
    { exec {_PHORD_TICK_FD}<&- } 2>/dev/null
    _PHORD_TICK_FD=0
  fi
  if (( _PHORD_TICK_PID > 0 )); then
    kill -TERM "$_PHORD_TICK_PID" 2>/dev/null
    _PHORD_TICK_PID=0
  fi
}

function _phord_tick_callback() {
  emulate -L zsh
  local fd=$1 err=$2 line
  if [[ -n "$err" && "$err" != "hup" ]] || ! IFS= read -r -u "$fd" line; then
    _phord_stop_tick
    return
  fi
  # Coalesce ticks that piled up while a foreground command ran
  while zselect -r "$fd" -t 0 2>/dev/null; do
    IFS= read -r -u "$fd" line || { _phord_stop_tick; return; }
  done

  _phord_compute_git_fingerprint
  if [[ "$REPLY" != "$_PHORD_GIT_FINGERPRINT" ]]; then
    _phord_git_start_async
  elif [[ -n "$_PHORD_GIT_CUR_GITDIR" ]] && (( _PHORD_GIT_FD == 0 && EPOCHSECONDS - _PHORD_GIT_LAST_DONE >= _PHORD_GIT_REFRESH_INTERVAL )); then
    _phord_git_start_async
  fi
  _phord_safe_reset_prompt
}

function _phord_start_tick() {
  _phord_stop_tick
  [[ -o interactive ]] || return 0
  local parent_pid=${sysparams[pid]:-$$}

  exec {_PHORD_TICK_FD}< <(
    zmodload zsh/system zsh/zselect 2>/dev/null || exit 0
    builtin print -r -- "${sysparams[pid]}" || exit 0
    while kill -0 "$parent_pid" 2>/dev/null; do
      zselect -t 100
      builtin print -r -- "tick" || exit 0
    done
  )

  IFS= read -r -u "$_PHORD_TICK_FD" _PHORD_TICK_PID 2>/dev/null
  zle -F "$_PHORD_TICK_FD" _phord_tick_callback
}

function _phord_preexec() {
  _PHORD_CMD_RAN=1
}

function _phord_precmd() {
  local cmd_ran=$_PHORD_CMD_RAN
  _PHORD_CMD_RAN=0

  _phord_compute_git_fingerprint
  if [[ "$REPLY" != "$_PHORD_GIT_FINGERPRINT" ]] || (( cmd_ran )); then
    _phord_git_start_async
  elif [[ -n "$_PHORD_GIT_CUR_GITDIR" ]] && (( _PHORD_GIT_FD == 0 && EPOCHSECONDS - _PHORD_GIT_LAST_DONE >= _PHORD_GIT_REFRESH_INTERVAL )); then
    _phord_git_start_async
  fi
}

function _phord_cleanup() {
  _phord_stop_tick
  _phord_stop_shimmer
  _phord_git_cancel_async
}

# Snap prompt back to steady cobalt-blue on Enter so scrollback isn't stuck mid-shimmer
function zle-line-finish() {
  if (( _PHORD_SHIMMER_ACTIVE && _PHORD_SHIMMER_POS != -999 )); then
    _PHORD_SHIMMER_POS=-999
    _phord_update_shimmer
    zle .reset-prompt
    zle -R
  fi
  (( ${+terminfo[rmkx]} )) && echoti rmkx
}
zle -la zle-line-finish || zle -N zle-line-finish

# ---------------------------------------------------------------------------
# Host style & prompt assembly
# ---------------------------------------------------------------------------
function _phord_init_host_style() {
  _PHORD_SHIMMER_ACTIVE=0
  _PHORD_HOST_COLOR=''
  if [ "$(whoami)" = "root" ]; then
    _PHORD_HOST_COLOR="+red"
  else
    case "$(hostname)" in
      phord-[xXtT]1*)           _PHORD_HOST_COLOR="+green"; ;;
      dev-phord)                _PHORD_HOST_COLOR="+blue"; ;;
      dev-phord3|dev-phord3.*)  _PHORD_SHIMMER_ACTIVE=1; _phord_update_shimmer; _phord_start_shimmer; ;;
      *)                        _PHORD_HOST_COLOR="+white red"; ;;
    esac
  fi
}

function build_prompt() {
  local reset=$(prompt_color)
  local exit_code='%(?..'$(prompt_piece +red '[$?]')')'
  local timestamp=$(prompt_piece +white '%D{%m/%f} %*')
  local dot=$(prompt_piece red '•')

  local userhost
  if (( _PHORD_SHIMMER_ACTIVE )); then
    userhost='$_PHORD_USERHOST'
  else
    userhost=$(prompt_piece "$_PHORD_HOST_COLOR" '%n@%m')
  fi

  local git_info=$(prompt_piece green '%3/$_PHORD_GIT_INFO')
  local prompt_char='» '
  local prompt="${exit_code}${userhost}${dot}${timestamp}${dot}${git_info}${prompt_char}"
  echo "$prompt"
}

_phord_init_host_style
_phord_git_start_async
PROMPT="$(build_prompt)"

add-zsh-hook preexec _phord_preexec
add-zsh-hook precmd _phord_precmd
add-zsh-hook zshexit _phord_cleanup

# Disabled: right-hand-side clock
#RPROMPT='[%*]'

# Update clock every second; trigger git refresh on HEAD/index/CWD change or 10s timer.
# Driven by a zle -F ticker, NOT TRAPALRM/TMOUT: zsh 5.8 runs queued signal traps
# from inside patmatch(), and a TRAPALRM that does its own pattern matching corrupts
# the interrupted match and segfaults the shell.  zle -F handlers only run while zle
# is idle waiting for input, so they can never interrupt other shell code.
_phord_start_tick

export LSCOLORS="exfxcxdxbxegedabagacad"
export LS_COLORS='no=00:fi=00:di=01;34:ln=00;36:pi=40;33:so=01;35:do=01;35:bd=40;33;01:cd=40;33;01:or=41;33;01:ex=00;32:*.cmd=00;32:*.exe=01;32:*.com=01;32:*.bat=01;32:*.btm=01;32:*.dll=01;32:*.tar=00;31:*.tbz=00;31:*.tgz=00;31:*.rpm=00;31:*.deb=00;31:*.arj=00;31:*.taz=00;31:*.lzh=00;31:*.lzma=00;31:*.zip=00;31:*.zoo=00;31:*.z=00;31:*.Z=00;31:*.gz=00;31:*.bz2=00;31:*.tb2=00;31:*.tz2=00;31:*.tbz2=00;31:*.avi=01;35:*.bmp=01;35:*.fli=01;35:*.gif=01;35:*.jpg=01;35:*.jpeg=01;35:*.mng=01;35:*.mov=01;35:*.mpg=01;35:*.pcx=01;35:*.pbm=01;35:*.pgm=01;35:*.png=01;35:*.ppm=01;35:*.tga=01;35:*.tif=01;35:*.xbm=01;35:*.xpm=01;35:*.dl=01;35:*.gl=01;35:*.wmv=01;35:*.aiff=00;32:*.au=00;32:*.mid=00;32:*.mp3=00;32:*.ogg=00;32:*.voc=00;32:*.wav=00;32:'

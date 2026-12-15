homebrew_prefix=$(brew --prefix)

# Advertise the active terminal palette to applications running inside Zellij.
# OMP's OSC 11 probe is not always available through Zellij, so it falls back
# to COLORFGBG. Keep this in sync with terminal-theme's runtime state:
# the final component is the background (0 dark, 15 light).
if [[ -n "$ZELLIJ" ]]; then
  if [[ -f "$HOME/.config/ghostty/theme.conf" ]] &&
    [[ "$(<"$HOME/.config/ghostty/theme.conf")" == *"theme = Flexoki Light"* ]]; then
    export COLORFGBG="0;15"
    _terminal_theme=light
  else
    export COLORFGBG="15;0"
    _terminal_theme=dark
  fi
  # New sessions otherwise start in theme_light: a fresh Ghostty tab answers Zellij's colour
  # scheme query with its built-in "light" default before window-theme is applied, and the
  # later dark update never reaches Zellij. Re-assert the terminal-theme state in the
  # background, after that startup report has landed.
  ( sleep 0.5; zellij action "set-${_terminal_theme}-theme" ) >/dev/null 2>&1 &!
  unset _terminal_theme
fi

# Guard against ZELLIJ_SESSION_NAME getting out of sync (see issues/002).
#
# ZELLIJ_SESSION_NAME can become stale for two reasons:
#   1. mise hook-env corruption — `cd` triggers mise's chpwd hook which
#      rewrites the environment and can overwrite ZELLIJ_SESSION_NAME with
#      a zombie/nonexistent session name.
#   2. Session renames — `zellij action rename-session` changes the socket
#      filename on disk but doesn't update ZELLIJ_SESSION_NAME in existing
#      shell processes.
#
# When ZELLIJ_SESSION_NAME points to a stale name, `zellij action` commands
# hang forever because they can't find the IPC socket.
#
# There's no zellij CLI to ask "which session is this pane in", so we derive
# it from the process tree and filesystem:
#   1. Walk up from $$ to find the `zellij --server <socket-path>` ancestor.
#   2. Get that server process's start time (epoch seconds via ps).
#   3. Compare against the birth time of each socket file in the zellij
#      socket directory (epoch seconds via stat -f %B).
#   4. The socket whose birth time matches is our session — its filename
#      is the current session name.
#
# This works because zellij creates the socket at server startup, and
# rename() preserves the file's birth time. So even after a session rename,
# the socket's birth time still matches the server process that created it.
if [[ -n "$ZELLIJ" && -n "$ZELLIJ_SESSION_NAME" ]]; then
  _zellij_resolve_session() {
    # Walk up process tree to find the zellij --server ancestor.
    local pid=$$ ppid cmd server_pid sock_path
    while (( pid > 1 )); do
      ppid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
      cmd=$(ps -o command= -p "$ppid" 2>/dev/null)
      if [[ "$cmd" == *"zellij --server "* ]]; then
        server_pid="$ppid"
        sock_path="${cmd##*--server }"
        break
      fi
      pid=$ppid
    done
    [[ -z "$server_pid" ]] && return 1

    local sock_dir="${sock_path%/*}"
    # Get server start time as epoch seconds.
    local server_epoch
    server_epoch=$(ps -o lstart= -p "$server_pid" 2>/dev/null)
    server_epoch=$(date -j -f "%a %d %b %H:%M:%S %Y " "$server_epoch " +%s 2>/dev/null)
    [[ -z "$server_epoch" ]] && return 1

    # Find the socket whose birth time matches the server's start time.
    local sock sock_epoch
    for sock in "$sock_dir"/*; do
      sock_epoch=$(stat -f %B "$sock" 2>/dev/null)
      if [[ "$sock_epoch" == "$server_epoch" ]]; then
        echo "${sock##*/}"
        return
      fi
    done
    return 1
  }

  _zellij_session_guard() {
    local real_name
    real_name=$(_zellij_resolve_session) || return
    if [[ "$ZELLIJ_SESSION_NAME" != "$real_name" ]]; then
      echo "[zellij] ZELLIJ_SESSION_NAME was '${ZELLIJ_SESSION_NAME}', restored to '${real_name}'"
      export ZELLIJ_SESSION_NAME="$real_name"
    fi
  }

  autoload -Uz add-zsh-hook
  add-zsh-hook precmd _zellij_session_guard
fi

# Set up spaceship prompt
SPACESHIP_CHAR_SYMBOL="➜  "
SPACESHIP_PROMPT_ADD_NEWLINE="false"
SPACESHIP_GIT_STATUS_COLOR="yellow"

# Custom dir section that trims the branch slug from worktree directory names.
# wt names worktree directories as <label>.<branch-slug>; this shows just <label>.
spaceship_dir_short() {
  local dir="${PWD##*/}"

  local toplevel=$(git rev-parse --show-toplevel 2>/dev/null)
  if [[ -n "$toplevel" && -f "$toplevel/.git" ]]; then
    local branch=$(git symbolic-ref --short HEAD 2>/dev/null)
    if [[ -n "$branch" ]]; then
      local slug="${branch//\//-}"
      dir="${dir%.${slug}}"
    fi
  fi

  # --suffix " ": the default dir section adds SPACESHIP_DIR_SUFFIX (a space);
  # overriding the section drops it, so without this the next section (e.g. node)
  # collides with the dir name -> "sortedvia".
  spaceship::section \
    --color "cyan" \
    --suffix " " \
    "$dir"
}

# Custom function to shorten Linear branch names and use a worktree icon.
# mikefisher/onc-9436-save-contact-card-banner-will-not-disappear-in-app -> onc-9436-save-contact-card-banner
spaceship_git_branch_short() {
  local branch=$(git symbolic-ref --short HEAD 2>/dev/null)
  [[ -z "$branch" ]] && return

  # Use nf-fa-tree icon in worktrees instead of the default branch icon.
  # Worktrees have a .git file (not directory) pointing to the main repo.
  local icon="$SPACESHIP_GIT_BRANCH_PREFIX"
  local toplevel=$(git rev-parse --show-toplevel 2>/dev/null)
  if [[ -f "$toplevel/.git" ]]; then
    icon=$'\uf1bb '
  fi

  # If branch matches Linear format, shorten it
  if [[ "$branch" =~ ^[^/]+/(onc-[0-9]+-[^-]+-[^-]+-[^-]+) ]]; then
    branch="${match[1]}"
  fi

  spaceship::section \
    --color "magenta" \
    --prefix " ${icon}" \
    --suffix " " \
    "$branch"
}

# Hide the default git branch, we'll use our custom one
SPACESHIP_GIT_BRANCH_SHOW=false

SPACESHIP_PROMPT_ORDER=(
  dir_short
  git_branch_short
  git

  golang
  node

  exec_time
  line_sep
  jobs
  exit_code
  char
)

setopt no_share_history
setopt extended_glob

alias ls="ls --color"
alias l="ls -Glah"
alias g="git"
alias kb="kubectl"
alias dc="docker-compose"
alias goland="nohup /opt/homebrew/bin/goland . &> /dev/null &"
alias tf="terraform"

# Attach to an existing zellij session named after the current directory.
# Attach-only: exits non-zero when there's no session, rather than creating
# one — use zr/zn for that, so `za` never silently makes a session you didn't
# expect. If attach fails (e.g. resurrection parse error zellij#4673),
# kills the broken session and starts fresh with --layout repo.
za() {
  local session_name="${PWD##*/}"
  if ! zellij list-sessions -n 2>/dev/null | grep -q "^${session_name} "; then
    echo "No existing '${session_name}' session found" >&2
    return 1
  fi
  echo "Found existing '${session_name}' session, trying to attach..."
  zellij attach "$session_name"
  if [[ $? -ne 0 ]]; then
    echo "Attach failed, killing broken session '$session_name' and starting fresh..."
    zellij kill-session "$session_name"
    zellij delete-session "$session_name" 2>/dev/null
    # -n not -l: --layout + --session adds tabs to an existing session
    # instead of creating one (zellij 0.43+).
    zellij --session "$session_name" --new-session-with-layout repo
  fi
}

# Kill any existing session named after the current directory and start fresh
# with the repo layout. Useful when you don't want to resurrect a stale or
# broken session. (Was `zn` — renamed to `zr` for "repo layout" so `zn` can
# mean a plain new session.)
zr() {
  local session_name="${PWD##*/}"
  _zellij_kill_session "${session_name}"
  echo "Creating session with repo layout..."
  zellij --session "$session_name" --new-session-with-layout repo
}

# Same nuke-and-recreate as zr, but with the nvim layout: a single pane
# running nvim, which offers a re-run prompt on quit instead of dropping to
# a shell. See src/.config/zellij/layouts/nvim.kdl.
zv() {
  local session_name="${PWD##*/}"
  _zellij_kill_session "${session_name}"
  echo "Creating session with nvim layout..."
  zellij --session "$session_name" --new-session-with-layout nvim
}

# Same nuke-and-recreate as zr, but with no layout: just an empty session
# with zellij's default single pane.
zn() {
  local session_name="${PWD##*/}"
  _zellij_kill_session "${session_name}"
  echo "Creating session..."
  zellij --session "$session_name"
}

# Shared by zr/zn: drop any existing session of this name so the following
# `zellij --session` creates a fresh one instead of resurrecting.
_zellij_kill_session() {
  local session_name="$1"
  if zellij list-sessions -n 2>/dev/null | grep -q "^${session_name} "; then
    echo "Destroying existing '${session_name}' session..."
    zellij kill-session "$session_name"
    zellij delete-session "$session_name" 2>/dev/null
  else
    echo "No existing '${session_name}' session found"
  fi
}

# tmux equivalents of za/zr: ta attaches (or creates), tn nukes and recreates.
# The repo layout matches what the C-b Tab swap binding expects: window
# `main` with claude on the left and nvim on the right, plus a hidden
# `holder` window whose shell pane gets swapped into main.2 on demand.
# Session name is the cwd basename, with `:` and `.` rewritten to `_`
# because tmux disallows them in session names.
ta() {
  local session_name="${PWD##*/}"
  session_name="${session_name//[:.]/_}"
  if tmux has-session -t="$session_name" 2>/dev/null; then
    echo "Found existing '${session_name}' session, attaching..."
  else
    echo "No existing '${session_name}' found, creating..."
    _tmux_repo_layout "$session_name"
  fi
  _tmux_enter "$session_name"
}

tn() {
  local session_name="${PWD##*/}"
  session_name="${session_name//[:.]/_}"
  if tmux has-session -t="$session_name" 2>/dev/null; then
    echo "Destroying existing '${session_name}' session..."
    tmux kill-session -t "$session_name"
  else
    echo "No existing '${session_name}' session found"
  fi
  echo "Creating session..."
  _tmux_repo_layout "$session_name"
  _tmux_enter "$session_name"
}

# Build the repo layout for a named tmux session. The right pane (nvim)
# starts at 66% of the window width — claude at 33% on the left. Resize
# has to be deferred via a one-shot client-attached hook because the
# detached session is sized 80x24; percentages applied at split time
# get converted to absolute cells and don't survive the resize when the
# client attaches with a real terminal size.
_tmux_repo_layout() {
  local session_name="$1"
  tmux new-session -d -s "$session_name" -n main -c "$PWD" 'claude'
  tmux split-window -h -t "$session_name:main" -c "$PWD" 'nvim'
  tmux new-window -d -t "$session_name:" -n holder -c "$PWD"
  tmux set-hook -t "$session_name" client-attached \
    "resize-pane -t $session_name:main.1 -x 33% ; set-hook -ut $session_name client-attached"
  # Seed the C-b w width cycle so the next press goes 33 → 50.
  tmux set-option -g @claude-width 33
}

# Attach (from outside tmux) or switch-client (from inside) to a session.
# Falls back to attach if switch-client fails, which happens after killing
# the session you were just in (your client is no longer attached).
_tmux_enter() {
  local session_name="$1"
  if [[ -n "$TMUX" ]] && tmux switch-client -t "$session_name" 2>/dev/null; then
    return
  fi
  tmux attach-session -t "$session_name"
}

# Switch to a worktree in a new zellij tab, creating the branch if needed.
# wt switch cds to the worktree via directives; cd back before running
# zellij action so mise/direnv restore the original env (otherwise hangs)
ws() {
  local main="$PWD"

  # Open an existing worktree directly, bypassing wt. Agents create worktrees and
  # then sometimes switch them to another branch, which makes wt refuse the switch
  # (path occupied) and the create (branch exists). Prefer the worktree that has
  # the branch checked out; else the one at wt's expected path (<repo>.<slug>).
  local existing
  existing="$(git worktree list --porcelain | awk -v ref="refs/heads/$1" '
    /^worktree / { path = substr($0, 10) }
    $0 == "branch " ref { print path; exit }')"
  if [[ -z "$existing" ]] && git show-ref --verify --quiet "refs/heads/$1"; then
    local suffix=".${1//\//-}"
    existing="$(git worktree list --porcelain | awk -v sfx="$suffix" '
      /^worktree / { p = substr($0, 10); if (substr(p, length(p) - length(sfx) + 1) == sfx) { print p; exit } }')"
    if [[ -n "$existing" ]]; then
      # Agents stack branches in one worktree and leave it on the top branch. Switch it
      # back to the requested branch when clean; if dirty, open it as-is rather than risk work.
      local current="$(git -C "$existing" branch --show-current)"
      if [[ -z "$(git -C "$existing" status --porcelain)" ]]; then
        echo "ws: switching $existing from $current to $1" >&2
        git -C "$existing" switch -q "$1" || return 1
      else
        echo "ws: $existing has uncommitted changes on $current; opening without switching to $1" >&2
      fi
    else
      echo "ws: branch '$1' exists but has no worktree — run 'wt switch $1'" >&2
      return 1
    fi
  fi
  if [[ -n "$existing" ]]; then
    _zellij_session_guard
    zellij action new-tab --layout repo --cwd "$existing"
    return
  fi

  # No worktree yet: create one. If the branch exists on the remote, fetch it
  # and use it as the base so the local branch tracks the remote (e.g. for existing PRs).
  if ! wt switch $1 2>/dev/null; then
    if git ls-remote --heads origin "$1" | grep -q "$1"; then
      git fetch origin "$1"
      wt switch --create $1 --base "origin/$1" || { cd "$main"; return 1; }
    else
      # Fetch latest master so new branches start from upstream HEAD.
      git fetch origin master
      wt switch --create $1 --base origin/master || { cd "$main"; return 1; }
    fi
  fi
  local wt_path="$PWD"
  cd "$main"
  # Belt and braces: if wt exited 0 but never cd'd us out of the main copy, the
  # worktree isn't there, so don't open a tab pointed at the main checkout.
  if [[ "$wt_path" == "$main" ]]; then
    echo "ws: no worktree for '$1' — not opening a tab" >&2
    return 1
  fi
  # Restore ZELLIJ_SESSION_NAME if mise hook-env corrupted it during wt switch (see issues/002).
  _zellij_session_guard
  # repo layout (claude + shell | nvim) so every worktree tab gets the full workflow.
  zellij action new-tab --layout repo --cwd "$wt_path"
}

# Enable tab completion
autoload -Uz compinit && compinit

# Install scripts
. $HOME/.zsh.d/z.sh

# Enable spaceship
source ${homebrew_prefix}/opt/spaceship/spaceship.zsh
# Enable mise
eval "$(mise activate zsh)"

# Navigate between "words" with option+(left|right)
# Requires alt+left and alt+right to be unbound in Ghostty config
# vi-style widgets stop at punctuation and whitespace
bindkey '^[[1;3D' vi-backward-word
bindkey '^[[1;3C' vi-forward-word


if [ -d "${homebrew_prefix}/share/google-cloud-sdk" ]; then
  source "${homebrew_prefix}/share/google-cloud-sdk/path.zsh.inc"
  source "${homebrew_prefix}/share/google-cloud-sdk/completion.zsh.inc"
fi

export PATH="/opt/homebrew/opt/postgresql@17/bin:$PATH"
export PATH="$HOME/bin:$HOME/.local/bin:/opt/homebrew/bin:$PATH"

if command -v wt >/dev/null 2>&1; then eval "$(command wt config shell init zsh)"; fi

# Added by LM Studio CLI (lms)
export PATH="$PATH:/Users/mbfisher/.lmstudio/bin"
# End of LM Studio CLI section
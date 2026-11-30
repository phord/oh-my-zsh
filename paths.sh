# paths.sh: all PATH setup, shared by every shell flavor.  Lives in the
# oh-my-zsh repo; ~/.paths is a symlink to it.
# Sourced (POSIX sh syntax) from:
#   ~/.profile  - before .bashrc and before the exec-to-zsh switchover
#   ~/.bashrc   - before its non-interactive early return (covers `ssh host cmd`)
#   ~/.zshenv   - every zsh, interactive or not
#   my.zshrc    - directly, so interactive zsh gets PATH even without ~/.zshenv
# Idempotent: an entry is only added if its directory exists and it isn't already in PATH.

_path_prepend() {
    [ -d "$1" ] || return 0
    case ":$PATH:" in
        *":$1:"*) ;;
        *) PATH="$1:$PATH" ;;
    esac
}
_path_append() {
    [ -d "$1" ] || return 0
    case ":$PATH:" in
        *":$1:"*) ;;
        *) PATH="$PATH:$1" ;;
    esac
}

export PYENV_ROOT="$HOME/.pyenv"
export PURITY_SRC="${PURITY_SRC:-$HOME/git/purity}"

# Prepended lowest-priority first; the last one ends up at the front of PATH.
_path_prepend "$HOME/go/bin"
_path_prepend "$HOME/sdk/go1.26.3/bin"   # newer than puppet's /usr/local/go (1.14)
_path_prepend "$HOME/.cargo/bin"
_path_prepend "$PYENV_ROOT/bin"
_path_prepend "$HOME/.local/bin"
_path_prepend "$HOME/bin"
_path_prepend "$HOME/.cascade-auto/bin"
_path_prepend "$HOME/.cascade-auto/shims"

_path_append "$PURITY_SRC/pb/bin"

export PATH
unset -f _path_prepend _path_append

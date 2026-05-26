#!/usr/bin/env bash
# elixirgitworktree — create or clean up feature git worktrees for Elixir projects.
#
# Usage:
#   elixirgitworktree create <slug> [branch]
#   elixirgitworktree remove <slug>
#   elixirgitworktree list
#
# Naming convention:
#   For a main worktree at  /path/to/<project>,
#   a feature worktree lives at  /path/to/<project>-<slug>.
#   The branch defaults to <slug> if not given.
#
# create — order of operations:
#   1. `git worktree add` from the main worktree.
#   2. Copy from main into the new worktree, if missing:
#        .env  .envrc  .tool-versions
#      Plain `cp`, so gitignore status (project or global) does not matter.
#      Also copy build artifacts if present (saves a full recompile):
#        deps/  _build/
#      Each worktree gets its own copy so compiles do not collide.
#   3. For shared agent config — if the entry is NOT tracked by git in main,
#      symlink it into the new worktree pointing at the main copy (single
#      source of truth). If it IS tracked, skip (git already provides it in
#      the worktree checkout). Covered entries:
#        Instructions:  AGENTS.md  CLAUDE.md  OPENCODE.md  opencode.md
#        Agent dirs:    .claude/  opencode/  .opencode/
#        Project cfg:   .mcp.json  opencode.json  opencode.jsonc
#      Settings nested under .claude/ and opencode/ (e.g. settings.json,
#      settings.local.json) come along for the ride via the dir symlinks.
#   4. Append a managed overrides block, idempotent (marker-guarded):
#        ELIXIR_ERL_OPTIONS="-setcookie <project>_<slug>"
#        MIX_TEST_PARTITION=_<slug>
#      Destination is chosen in this order:
#        a) .env exists  → append KEY="value" lines there
#        b) .envrc exists → append `export KEY="value"` lines there
#        c) neither      → warn and skip
#      <slug> is the worktree dir basename sanitized to [A-Za-z0-9_].
#   5. If `direnv` is on PATH and the worktree has a .envrc, run
#      `direnv allow .` so the user's shell picks it up on cd.
#
# remove:
#   * If the worktree has an executable .worktree-cleanup or
#     .claude/worktree-cleanup script, run it inside the worktree first.
#     This is where projects put their own teardown (e.g. for isolated test
#     DBs: `MIX_ENV=test mix ecto.drop`).
#   * Then `git worktree remove`s the directory.
#   * Both steps prompt for confirmation.
#
# Must be run from inside any worktree of the target project (main or linked).

set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  elixirgitworktree create <slug> [branch]
  elixirgitworktree remove <slug>
  elixirgitworktree list

Examples:
  elixirgitworktree create auth-rework
  elixirgitworktree create auth-rework feature/auth-rework
  elixirgitworktree remove auth-rework
EOF
}

die() { echo "error: $*" >&2; exit 1; }

confirm() {
  local reply
  read -r -p "$1 [y/N] " reply
  [[ "$reply" =~ ^[Yy]$ ]]
}

# Sanitize to [A-Za-z0-9_], collapse runs of _ and trim leading/trailing _.
sanitize() {
  printf '%s' "$1" | tr -c '[:alnum:]' '_' | sed 's/__*/_/g; s/^_//; s/_$//'
}

# git worktree list --porcelain prints the main worktree first.
find_main_worktree() {
  git rev-parse --is-inside-work-tree >/dev/null 2>&1 \
    || die "not inside a git worktree — cd into the project checkout first"
  git worktree list --porcelain | awk '/^worktree / { print $2; exit }'
}

# True if any path matching <name> is tracked in the given worktree.
is_tracked() {
  local wt="$1" name="$2"
  [ -n "$(git -C "$wt" ls-files -- "$name" 2>/dev/null)" ]
}

# Copy a path from main into target if it exists in main and is missing in
# target. Uses plain cp so gitignore status is irrelevant.
copy_if_missing() {
  local main_wt="$1" target="$2" name="$3"
  if [ -e "$main_wt/$name" ] && [ ! -e "$target/$name" ]; then
    cp -r "$main_wt/$name" "$target/$name"
    echo "[worktree] copied $name from main"
  fi
}

# Share an entry from main into target:
#   * tracked by git in main → skip (git already checked it out into target)
#   * untracked (gitignored or otherwise) → symlink into main
# Skips silently if the entry is missing in main, or already present in target.
share_if_untracked() {
  local main_wt="$1" target="$2" name="$3"
  [ -e "$main_wt/$name" ] || return 0
  [ -e "$target/$name" ] || [ -L "$target/$name" ] && {
    [ -e "$target/$name" ] && return 0
    [ -L "$target/$name" ] && return 0
  }

  if is_tracked "$main_wt" "$name"; then
    echo "[worktree] $name is tracked by git — leaving worktree's checkout untouched"
    return 0
  fi

  ln -s "$main_wt/$name" "$target/$name"
  echo "[worktree] symlinked $name → $main_wt/$name (untracked in main)"
}

# Append the managed overrides block exactly once.
#   * If .env exists in the worktree, append KEY="value" lines there.
#   * Otherwise, if .envrc exists, append `export KEY="value"` lines there.
#   * Otherwise, warn — there's nowhere to put the overrides.
inject_overrides() {
  local target="$1" project_slug="$2" wt_slug="$3"
  local env_file="$target/.env"
  local envrc_file="$target/.envrc"
  local marker="# worktree-overrides (managed)"
  local target_file="" fmt=""

  if [ -f "$env_file" ]; then
    target_file="$env_file"
    fmt="env"
  elif [ -f "$envrc_file" ]; then
    target_file="$envrc_file"
    fmt="envrc"
  else
    echo "[worktree] WARNING: neither .env nor .envrc found in $target — skipping mix/cookie overrides" >&2
    return 0
  fi

  if grep -q "^$marker" "$target_file"; then
    echo "[worktree] overrides block already present in $(basename "$target_file") — skipping"
    return 0
  fi

  if [ "$fmt" = "env" ]; then
    {
      printf '\n'
      printf '%s — slug: %s\n' "$marker" "$wt_slug"
      printf 'ELIXIR_ERL_OPTIONS="-setcookie %s_%s"\n' "$project_slug" "$wt_slug"
      printf 'MIX_TEST_PARTITION=_%s\n' "$wt_slug"
    } >> "$target_file"
  else
    {
      printf '\n'
      printf '%s — slug: %s\n' "$marker" "$wt_slug"
      printf 'export ELIXIR_ERL_OPTIONS="-setcookie %s_%s"\n' "$project_slug" "$wt_slug"
      printf 'export MIX_TEST_PARTITION=_%s\n' "$wt_slug"
    } >> "$target_file"
  fi
  echo "[worktree] appended overrides to $(basename "$target_file") (cookie ${project_slug}_${wt_slug}, partition _${wt_slug})"
}

cmd_create() {
  local raw_slug="${1:-}"
  local branch="${2:-$raw_slug}"
  [ -z "$raw_slug" ] && { usage; exit 1; }

  local main_wt parent project_dir project_slug target wt_slug
  main_wt="$(find_main_worktree)"
  [ -n "$main_wt" ] || die "could not determine main worktree"
  parent="$(dirname "$main_wt")"
  project_dir="$(basename "$main_wt")"
  project_slug="$(sanitize "$project_dir")"
  target="$parent/${project_dir}-${raw_slug}"
  wt_slug="$(sanitize "$(basename "$target")")"

  [ -e "$target" ] && die "$target already exists"

  echo "Project:       $project_dir"
  echo "Main worktree: $main_wt"
  echo "Creating:      $target"
  echo "Branch:        $branch"
  echo

  git -C "$main_wt" worktree add "$target" -b "$branch"

  # Per-worktree files: copy (kept independent because we mutate .env).
  copy_if_missing "$main_wt" "$target" ".envrc"
  copy_if_missing "$main_wt" "$target" ".env"
  copy_if_missing "$main_wt" "$target" ".tool-versions"

  # Build artifacts: copy independent copies so each worktree compiles on its own.
  copy_if_missing "$main_wt" "$target" "deps"
  copy_if_missing "$main_wt" "$target" "_build"

  # Shared agent config: symlink if untracked, skip if tracked.
  # Instructions
  share_if_untracked "$main_wt" "$target" "AGENTS.md"
  share_if_untracked "$main_wt" "$target" "CLAUDE.md"
  share_if_untracked "$main_wt" "$target" "OPENCODE.md"
  share_if_untracked "$main_wt" "$target" "opencode.md"
  # Agent dirs (settings.json / settings.local.json ride along inside these)
  share_if_untracked "$main_wt" "$target" ".claude"
  share_if_untracked "$main_wt" "$target" "opencode"
  share_if_untracked "$main_wt" "$target" ".opencode"
  # Project-level config files
  share_if_untracked "$main_wt" "$target" ".mcp.json"
  share_if_untracked "$main_wt" "$target" "opencode.json"
  share_if_untracked "$main_wt" "$target" "opencode.jsonc"

  inject_overrides "$target" "$project_slug" "$wt_slug"

  if command -v direnv >/dev/null 2>&1 && [ -f "$target/.envrc" ]; then
    if ( cd "$target" && direnv allow . >/dev/null 2>&1 ); then
      echo "[worktree] ran direnv allow ."
    else
      echo "[worktree] direnv allow failed (non-fatal)" >&2
    fi
  fi

  echo
  echo "Done. Next:"
  echo "  cd $target"
}

# Find a project-defined cleanup hook inside the worktree, if any.
find_cleanup_hook() {
  local wt="$1"
  for candidate in "$wt/.worktree-cleanup" "$wt/.claude/worktree-cleanup"; do
    if [ -x "$candidate" ]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

cmd_remove() {
  local raw_slug="${1:-}"
  [ -z "$raw_slug" ] && { usage; exit 1; }

  local main_wt parent project_dir target
  main_wt="$(find_main_worktree)"
  [ -n "$main_wt" ] || die "could not determine main worktree"
  parent="$(dirname "$main_wt")"
  project_dir="$(basename "$main_wt")"
  target="$parent/${project_dir}-${raw_slug}"

  [ -d "$target" ] || die "no worktree at $target"
  [ "$target" = "$main_wt" ] && die "refusing to operate on the main worktree"

  echo "Project:  $project_dir"
  echo "Worktree: $target"
  echo

  local hook
  if hook="$(find_cleanup_hook "$target")"; then
    if confirm "Run cleanup hook $hook?"; then
      (cd "$target" && "$hook")
    else
      echo "skipped cleanup hook"
    fi
  else
    echo "[worktree] no .worktree-cleanup hook found — skipping project teardown"
  fi

  if confirm "Run git worktree remove $target ?"; then
    git -C "$main_wt" worktree remove "$target"
  else
    echo "skipped worktree remove"
  fi
}

cmd_list() {
  local main_wt
  main_wt="$(find_main_worktree)"
  git -C "$main_wt" worktree list
}

main() {
  local sub="${1:-}"
  shift || true
  case "$sub" in
    create)            cmd_create "$@" ;;
    remove|cleanup)    cmd_remove "$@" ;;
    list|ls)           cmd_list "$@" ;;
    -h|--help|help|"") usage ;;
    *)                 usage; exit 1 ;;
  esac
}

main "$@"

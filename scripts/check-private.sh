#!/bin/zsh
# Stops a commit or push that holds private data. Runs as a git hook: git config core.hooksPath scripts/hooks
cd "$(git rev-parse --show-toplevel)"
FILES=$(git ls-files; git diff --cached --name-only --diff-filter=d)
BAD=$(echo "$FILES" | grep -iE '\.(csv|sunsetvault|vault|p12|pem|key|cer|mobileprovision)$|(^|/)\.env')
# Real addresses: only example.com and GitHub's private addresses may appear.
MAIL=$(git grep --cached -IhoE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' | grep -viE '@(([a-z]+\.)?example\.(com|org)|users\.noreply\.github\.com|[0-9]x?\.png)$' | sort -u)
KEYS=$(git grep --cached -IlE 'BEGIN [A-Z ]*PRIVATE[ ]KEY|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9]')
# Folder names on a Mac hold the owner's name.
HOMES=$(git grep --cached -IhoE '/Users/[A-Za-z0-9._-]+' | grep -v '^/Users/Shared$' | sort -u)
WHO=$(git config user.email | grep -v 'users.noreply.github.com$')
if [[ -n "$BAD$MAIL$KEYS$HOMES$WHO" ]]; then
  echo "Stopped: private data found"; echo "$BAD\n$MAIL\n$KEYS\n$HOMES\n$WHO" | sed '/^$/d'; exit 1
fi

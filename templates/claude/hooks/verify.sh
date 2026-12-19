#!/bin/bash
# Claude Code Stop hook. Before Claude finishes a turn in which C#, Razor or project files differ
# from main, it builds the solution, runs the fast tests and checks formatting. On failure it hands
# the errors back to Claude once (exit 2); it never blocks twice in a row, so it can't loop.

input=$(cat)
cd "${CLAUDE_PROJECT_DIR:-.}" || exit 0
solution=$(ls ./*.slnx 2>/dev/null | head -1)
[ -n "$solution" ] || exit 0

base=$(git merge-base HEAD origin/main 2>/dev/null || git merge-base HEAD main 2>/dev/null) || exit 0
changed=$( { git diff --name-only "$base"; git ls-files --others --exclude-standard; } \
  | grep -E '\.(cs|razor|csproj|props|targets)$' )
[ -n "$changed" ] || exit 0

# Skip when nothing has changed since the last successful check.
state=$( { git diff "$base"; git ls-files --others --exclude-standard -z | xargs -0 cat 2>/dev/null; } \
  | git hash-object --stdin )
stamp="$(git rev-parse --git-dir)/claude-verify-ok"
[ -f "$stamp" ] && [ "$(cat "$stamp")" = "$state" ] && exit 0

failures=""
if ! output=$(dotnet build "$solution" 2>&1); then
  failures+="Build failed:
$(grep -E ' error [A-Z]+[0-9]+' <<<"$output" | sed 's/ \[.*\]$//' | sort -u | head -20)

"
else
  # Fast tests only: integration and end-to-end tests need Docker or a running app.
  for project in $(find tests -name '*.csproj' -not -name '*IntegrationTests*' -not -name '*EndToEndTests*' 2>/dev/null | sort); do
    output=$(dotnet test "$project" --no-build 2>&1) || failures+="Tests failed in $project:
$(grep -E '^\s*Failed |Failed!' <<<"$output" | head -15)

"
  done
fi

output=$(dotnet format "$solution" --verify-no-changes --no-restore 2>&1) || failures+="Formatting (run dotnet format):
$(grep -E 'error' <<<"$output" | sed 's/ \[.*\]$//' | sort -u | head -15)

"

if [ -z "$failures" ]; then
  echo "$state" > "$stamp"
  exit 0
fi

if grep -qE '"stop_hook_active" *: *true' <<<"$input"; then
  printf '{"systemMessage": "Verify hook: the build, tests or formatting still fail after one attempt to fix them."}\n'
  exit 0
fi

printf 'The build, tests or formatting fail for your changes. Fix these before finishing:\n\n%s' "$failures" >&2
exit 2

#!/bin/sh
# PreToolUse(Bash) hook, pure POSIX sh (no node, no jq): the desktop app may run hooks with a bare PATH.
# Applies to everyone. Sitecore serialization push is blocked (it can overwrite live content and belongs to the
# back-end team; run it yourself in a terminal if you mean it), except to non-production environments the project
# lists in .content-ops/ser-push-envs, which ask. Recursive deletes ask first. Exit 2 blocks.
INPUT=$(cat)
case "$INPUT" in *'"tool_name"'*) case "$INPUT" in *'"tool_name"'*'"Bash"'*) ;; *) exit 0;; esac;; esac
# extract the "command" string from the JSON (handles \" inside), then unescape
CMD=$(printf '%s' "$INPUT" | sed 's/\\"/@@Q@@/g' | sed -n 's/.*"command"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 | sed 's/@@Q@@/"/g; s/\\n/ /g; s/\\t/ /g; s/\\\\/\\/g')
[ -z "$CMD" ] && exit 0

# Text inside quotes is data (grep patterns, echo), unless it is a shell payload (sh -c "...").
NOQ=$(printf '%s' "$CMD" | sed "s/\"[^\"]*\"//g; s/'[^']*'//g")
PAYLOAD=""
if printf '%s' "$CMD" | grep -Eq '(^|[^A-Za-z0-9_-])(sh|bash|zsh|dash)[[:space:]]+-l?c[[:space:]]+["'"'"']'; then PAYLOAD="$CMD"; fi
SCAN="$NOQ
$PAYLOAD"

SERPUSH='sitecore[[:space:]]+(serialization|ser)[[:space:]]+push|(^|[[:space:]])ser[[:space:]]+push'
if printf '%s' "$SCAN" | grep -Eq "$SERPUSH"; then
  # Blocked unless the project opts in: $CLAUDE_PROJECT_DIR/.content-ops/ser-push-envs lists the environment names
  # (one per line, # comments) that ser push may target. Even then it is an "ask", never an allow. Every push in the
  # command must name its environment (-n / --environment-name), be listed, and not look like production.
  ALLOW_FILE=""; [ -n "$CLAUDE_PROJECT_DIR" ] && ALLOW_FILE="$CLAUDE_PROJECT_DIR/.content-ops/ser-push-envs"
  ALLOWED=""
  if [ -n "$ALLOW_FILE" ] && [ -f "$ALLOW_FILE" ]; then
    ALLOWED=$(sed 's/#.*//' "$ALLOW_FILE" | tr -s ' \t\r' '\n\n\n' | grep -v '^$' | tr '\n' ' ')
  fi
  BAD=""; ENVS=""
  if [ -z "$ALLOWED" ]; then
    BAD="this project has not opted in (no environments in .content-ops/ser-push-envs)"
  else
    set -f; OLDIFS=$IFS; IFS='
'
    for SEG in $(printf '%s' "$SCAN" | tr ';|&()' '\n\n\n\n\n'); do
      printf '%s' "$SEG" | grep -Eq "$SERPUSH" || continue
      E=$(printf '%s' "$SEG" | sed -n -E 's/.*(^|[[:space:]])(-n|--environment-name)([[:space:]]+|=)([^[:space:]]+).*/\4/p' | head -n 1 | tr -d "\"'")
      if [ -z "$E" ]; then BAD="a push does not name its environment (-n <name>)"; break; fi
      if printf '%s' "$E" | grep -q '[^A-Za-z0-9_.-]'; then BAD="environment name \"$E\" is not a plain name"; break; fi
      if printf '%s' "$E" | grep -Eiq 'prod|prd|live'; then BAD="\"$E\" looks like production, which is never allowed"; break; fi
      case " $ALLOWED " in *" $E "*) case " $ENVS " in *" $E "*) ;; *) ENVS="${ENVS:+$ENVS, }$E";; esac;; *) BAD="\"$E\" is not listed in .content-ops/ser-push-envs"; break;; esac
    done
    IFS=$OLDIFS; set +f
    [ -z "$BAD" ] && [ -z "$ENVS" ] && BAD="no environment found"
  fi
  if [ -n "$BAD" ]; then
    echo "Blocked: Sitecore serialization push can overwrite live content and goes through the back-end team; $BAD. A project can allow named non-production environments in .content-ops/ser-push-envs. Otherwise run it yourself in a terminal." >&2
    exit 2
  fi
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"%s"}}' "SERIALIZATION PUSH to $ENVS: writes the serialized items over what is in Sitecore on that environment. This project allows ser push to: $(printf '%s' "$ALLOWED" | sed 's/ *$//; s/ /, /g') (.content-ops/ser-push-envs). Approve only if you asked for this push, for this scope."
  exit 0
fi
if printf '%s' "$SCAN" | grep -Eq '(^|[^A-Za-z0-9_-])rm([[:space:]]+(-[a-zA-Z]+|--[a-z-]+))*[[:space:]]+(-[a-zA-Z]*[rR][a-zA-Z]*|--recursive)|(^|[^A-Za-z0-9_-])rm([[:space:]]+(-[a-zA-Z]+|--[a-z-]+))*[[:space:]]+(-[a-zA-Z]*f[a-zA-Z]*|--force).*(-[a-zA-Z]*[rR]|--recursive)|find[[:space:]].*[[:space:]]-delete([[:space:]]|$)'; then
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"%s"}}' "RECURSIVE DELETE: this removes a folder and everything in it. Check the path is only what you meant to delete, including tracked project files, before you approve."
  exit 0
fi
exit 0

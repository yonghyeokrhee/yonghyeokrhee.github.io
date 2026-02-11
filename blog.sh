#!/bin/bash
# Launch blog editing environment in tmux
SESSION="blog"
BLOG_DIR="$HOME/mylog"

# Kill existing session if any
tmux kill-session -t $SESSION 2>/dev/null

# Create session with nvim as main pane
tmux new-session -d -s $SESSION -c "$BLOG_DIR" -n editor "nvim ."

# Split right: jekyll serve with livereload
tmux split-window -h -t $SESSION:editor -c "$BLOG_DIR" \
  "bundle exec jekyll serve --livereload --port 4001 2>&1; read"

# Split bottom-right: claude code
tmux split-window -v -t $SESSION:editor.2 -c "$BLOG_DIR"

# Layout: editor 60%, right side split between jekyll + terminal
tmux select-layout -t $SESSION:editor main-vertical
tmux resize-pane -t $SESSION:editor.1 -x "60%"

# Focus on editor
tmux select-pane -t $SESSION:editor.1

# Attach
tmux attach -t $SESSION

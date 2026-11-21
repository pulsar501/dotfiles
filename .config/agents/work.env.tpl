# Template for ${XDG_CONFIG_HOME:-~/.config}/agents/<profile>.env
# op:// references only. Copy, rename to <profile>.env, replace placeholders.
GITLAB_TOKEN=op://VAULT/ITEM/token
AGENT_API_KEY=op://VAULT/ITEM/api-key
# Optional overlay: profile-specific facts for the agent (note body).
AGENT_OVERLAY=op://VAULT/OVERLAY_ITEM/notesPlain

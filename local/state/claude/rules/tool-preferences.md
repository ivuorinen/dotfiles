# Tool Preferences

Use `rg` for code search, not `grep`.
Use `fd` to search files, not `find`.
Always use full absolute paths when changing directories.
Always use `which <tool>` to locate tool paths before using them.
Check `date` before writing any current-date value.

All shell command execution and web fetching must go through context-mode MCP
tools. See `context-mode.md` for the complete rule and the exhaustive list of
allowed direct `Bash` calls.

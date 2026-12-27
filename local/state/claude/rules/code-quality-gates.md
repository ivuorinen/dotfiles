# Code Quality Gates

EditorConfig violations are blocking errors — fix them always.
Read `.editorconfig` and apply its rules to all generated code.
Run autofixers before attempting linters.
Never simplify linting configuration to make it pass — read the schema, follow the schema.
Never decide a linting issue is acceptable — linting tools encode the decisions.
Always treat all linting errors as blocking.
Never modify linting configuration unless explicitly instructed to; check tool version before editing.

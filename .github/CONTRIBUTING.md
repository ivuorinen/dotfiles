# Contributing

This is a personal dotfiles repository with a single maintainer. Outside pull
requests are welcome; this page links to where each requirement is defined
rather than repeating it.

## Setup

Linting and testing run from the clone; nothing needs to be installed into
your home directory.

```bash
git clone https://github.com/ivuorinen/dotfiles.git
cd dotfiles
mise install       # lint/test toolchain, bats and its helper libraries, rush and prek (.mise/config.toml)
prek install       # installs the pre-commit, commit-msg and pre-push hooks
```

On macOS the suite also needs bash 4+ and GNU coreutils (`gtimeout`) ahead of
`/bin/bash` on PATH, as CI installs them; fish is optional (its tests skip
without it):

```bash
brew install bash coreutils fish
# or, without Homebrew (mise's experimental brew bootstrap):
mise bootstrap packages apply brew:bash brew:coreutils brew:fish
```

Do not run `./install` or `./install --links` to contribute. They symlink these
dotfiles into `~` and `~/.config` with forced links, replacing your own shell rc
files and app configs. They are meant for the maintainer's machines.

## Checks

Run these before opening a pull request. The full command catalogue, including
each `lint-*` step, is [docs/commands.md](../docs/commands.md).

```bash
mise run fix             # autofixers first
mise run lint            # every lint step; must pass with no warnings
mise run test            # full test run, in parallel through rush
mise run test -- --filter-tags dfm   # one area of the suite
bats tests/<file>.bats   # one bats file
```

A new bats file carries a `# bats file_tags=` line and calls `common_setup`,
which gives each test its own `HOME`; the pre-commit hook rejects a file
without either. The tags and the rest of the conventions:
[.claude/rules/run-tests-before-push.md](../.claude/rules/run-tests-before-push.md).
The pre-push hook runs only the bats files your push affects, and CI runs the
whole suite.

## Commit convention

Conventional Commits, enforced by commitlint on the commit-msg hook. Format,
allowed types and length limits: [.claude/rules/commit-format.md](../.claude/rules/commit-format.md).

## Pull requests

- The PR title must also be a Conventional Commit; the
  [semantic-pr](workflows/semantic-pr.yml) workflow checks it.
- Reviewers are assigned from [CODEOWNERS](CODEOWNERS).
- Follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Security

Report vulnerabilities as described in [SECURITY.md](SECURITY.md), not in a
public issue.

## License

The repository's own work is under the MIT [LICENSE](../LICENSE). Third-party
portions keep their own licenses; [NOTICE](../NOTICE) lists them.

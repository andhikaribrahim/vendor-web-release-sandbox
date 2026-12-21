# Release automation scripts

Shared scripts for computing the next release version and guarding PR titles.

## PR title format

Every PR into a feature or release branch must be titled:

```
<type>[!]: @<user> <summary>
```

`@<user>` is the repo convention (recommended); the parser accepts any
`<type>[!]: <summary>` so older PRs without the handle (e.g. #479) still yield a
bump. A summary is always required; an invalid or missing type fails the guard.

| Rule (highest bump wins) | Bump |
| --- | --- |
| `<type>!:` in the title, or `BREAKING CHANGE` / `BREAKING-CHANGE` in the body | major |
| `feat:` | minor |
| `fix:`, `perf:`, `refactor:`, `revert:`, `chore:`, `docs:`, `ci:`, `test:`, `style:`, `build:` | patch |

Every release gets at least a patch bump, even when no PRs are found.
A PR whose title does not match the format makes `next-version.sh` exit non-zero.

## Branches

- **Title guard** (`pr-title-guard.yml`): runs on `pull_request` (opened, edited,
  synchronize) for every base branch that is not `production` or `dev`. `production`
  is exempt because release PRs use `release: @user release vX.Y.Z`; `dev` is the
  integration branch. All other bases (`release-*`, feature branches, etc.) are guarded.
- **Version input** (`next-version.sh`): for each given branch it reads merged PRs
  into that branch, then recurses into the head branches of those PRs. Sub-PR recursion
  skips `production`, `release-*`, `develop`, `dev`, `main`, and `master`.

## Scripts

- `pr-title.sh` — shared title parser (`validate`, `bump`, `type`; or source it and
  call `pr_title_parse`, `pr_title_bump`, `pr_title_reason`). Used by both the title
  guard and `next-version.sh`.
- `next-version.sh <base-version> <branch>... [-R owner/repo]` — prints the next
  version, the winning bump, and the reason per PR.
- `pr-title.test.sh`, `next-version.test.sh` — unit tests, run in CI by
  `release-next-version-tests.yml`.

## Example

```
$ .github/scripts/release/next-version.sh 1.7.31 release-v1.7.32
next-version: 1.8.0
base-version: 1.7.31
bump: minor
reasons (2 PRs):
  #578 patch (fix) fix-product-info-alignment -> release-v1.7.32: fix: @andhikaribrahim ...
  #577 minor (feat) feature/WP-6262-insight-update-modal -> release-v1.7.32: feat: @andhikaribrahim ...
```

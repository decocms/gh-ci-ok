# gh ci-ok

Run a repository's CI on your own machine, or on GitHub Actions, and either one marks the commit green. Both write the
same commit status, `ci-ok`, and branch protection requires only that status. One run per commit: when you start a
local run, the Actions runs for that commit are cancelled, and while it runs, a new Actions run skips its work.

- `gh ci-ok`: a `gh` extension (bash). It runs the command in `.github/ci-ok.yml` and posts `ci-ok`.
- `decocms/gh-ci-ok/gate@v1`: a cheap first job. Its output `skip` is `true` when the commit already has `ci-ok`
  success, or a local run on it is alive.
- `decocms/gh-ci-ok/post@v1`: a last job. It posts `ci-ok` = success when the CI jobs passed. It never posts failure,
  so a red Actions run does not undo a local signoff (the failed job stays visible in the run).

## Install

```bash
gh extension install decocms/gh-ci-ok
```

The repository is named `gh-ci-ok` because `gh` installs extensions only from repositories whose name starts with
`gh-`. The command is `gh ci-ok`.

## Sign off a commit locally

Commit, push, then:

```bash
gh ci-ok                 # the `run:` command
gh ci-ok --quick         # the `quick:` command, when the repository has one
gh ci-ok --rerun-remote  # on failure or Ctrl-C, hand the commit back to Actions
gh ci-ok status          # the ci-ok status of HEAD
gh ci-ok rerun           # re-run the Actions runs of HEAD
```

What `gh ci-ok` does:

1. Refuses a dirty tree (also untracked files) and a HEAD that is not on GitHub. The signoff is for the pushed commit.
2. Posts `ci-ok` = pending, "local run by `<you>` in progress", and cancels the queued and running Actions runs of the
   gated workflows for HEAD. It does not cancel a push run on the default branch: that run verifies a merge.
3. Runs the command from the repository root. Every 5 minutes it posts the pending status again (a heartbeat).
4. Exit 0: `ci-ok` = success, "local signoff by `<you>`". Otherwise `ci-ok` = failure with the exit code. Ctrl-C (or
   SIGTERM, SIGHUP): `ci-ok` = failure, "aborted". After a failure, `gh ci-ok rerun` (or `--rerun-remote`) re-runs the
   newest finished Actions run of each gated workflow; the gate sees the failure and lets CI run.

A crashed local run stops its heartbeat. After `stale-minutes` (default 15) the gate treats its pending status as stale
and CI runs again. Re-run the workflow, or push again.

## Adopt it in a repository

1. `.github/ci-ok.yml`, the same checks as the CI workflow, one `key: value` per line:

   ```yaml
   run: make build && make test   # required
   quick: make build              # optional: gh ci-ok --quick
   workflows: ci.yml              # optional; default: every workflow that uses decocms/gh-ci-ok/gate
   ```

2. The CI workflow: a `gate` job first, `if:` on the expensive jobs, and a `ci-ok-post` job last.

   ```yaml
   jobs:
     gate:
       runs-on: ubuntu-latest
       permissions:
         statuses: read
       outputs:
         skip: ${{ steps.gate.outputs.skip }}
       steps:
         - id: gate
           uses: decocms/gh-ci-ok/gate@v1

     build: # each expensive job
       needs: gate
       if: needs.gate.outputs.skip != 'true'
       # ...

     ci-ok-post: # not `ci-ok`: see below
       needs: [gate, build] # the gate and every job that must pass
       if: always()
       runs-on: ubuntu-latest
       permissions:
         statuses: write
       steps:
         - uses: decocms/gh-ci-ok/post@v1
           with:
             needs: ${{ toJSON(needs) }}
   ```

   Do not name a job `ci-ok`. A job's check run has the job's name, and a required check named `ci-ok` accepts a
   check run as well as a status, so a green `ci-ok` job would satisfy it even when it posted nothing.

   With `needs`, `post` posts only when no job failed or was cancelled, at least one job other than the gate
   succeeded, and the gate did not skip the work. A job skipped by its own `if:` (a main-only job on a pull request)
   is fine.

3. Branch protection (or a ruleset) on the default branch: require the status check `ci-ok`, source "any source"
   (not "GitHub Actions": a local signoff comes from a person's token). Then remove the old required checks, which a
   cancelled or skipped run would leave red or empty.

The gate never skips a manual run (`workflow_dispatch`) or a push to the default branch. It also never fails: if it
cannot read the status, it outputs `skip=false`.

## Trust model

A commit status is a claim. Anyone with write access to the repository can post `ci-ok` = success on any commit, with
`gh ci-ok` or with one `gh api` call, without running anything. The description says who signed off ("local signoff by
`<login>`", or "GitHub Actions" with a link to the run). Use it in teams that already trust everyone with write access
to merge. It is no protection against a person with write access who wants to merge red code; GitHub Actions alone is
not either, because that person can change the workflow.

Pull requests from forks get a read-only token, so `post` cannot write `ci-ok` and only warns. A maintainer signs the
pull request off: `gh pr checkout <number> && gh ci-ok`. Dependabot's pull requests are the same.

The local run is as good as the machine and the command. A check that Actions runs on another operating system (a
Windows or Linux build matrix, for example) is not covered by a run on a Mac. Write such gaps in the repository's docs.

## Private repositories

Required status checks on a private repository need a paid GitHub plan (Team or higher) or a public repository. On the
Free plan, `ci-ok` still shows on each pull request and commit, but nothing enforces it.

## Versions

`@v1` moves with compatible fixes. Pin a commit SHA if your repository pins its actions.

## Credits

The idea and the clean-tree check come from [basecamp/gh-signoff](https://github.com/basecamp/gh-signoff)
(MIT), which signs off with a status per person. `gh ci-ok` adds the Actions side: one `ci-ok` status that either path
writes, the gate that skips a signed-off commit, and the cancellation of duplicate runs.

## License

MIT

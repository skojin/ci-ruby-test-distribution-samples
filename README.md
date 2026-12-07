# RSpec: standalone script

RSpec client for [Test Distributor](https://github.com/skojin/test-distributor), an open-source, self-hosted alternative to [Knapsack](https://github.com/knapsackpro/knapsack).

One file, no gem: [`bin/sliced-rspec.rb`](bin/sliced-rspec.rb). Copy it into your project.

Other examples: see the [`master`](https://github.com/skojin/ci-ruby-test-distribution-samples) branch.

## How it works

`bin/sliced-rspec.rb` has two roles:

1. **CLI** (run directly): collects `spec/**/*_spec.rb`, sends the list to `POST /api/slice` (gzip-compressed), prints the assigned files and `exec`s `bundle exec rspec` with them.
2. **RSpec formatter** (`TestDistributorFormatter`, loaded into that rspec process via `--require`): measures wall-clock time per top-level example group (so `before(:all)` / `let_it_be` setup is counted) and reports timings and failed files to `POST /api/timings` when the run ends. Failed files let the server detect flaky tests when the CI job is re-run.

## Usage

```bash
export TEST_DISTRIBUTOR_URL=http://host:3000
export TEST_DISTRIBUTOR_TOKEN=secret123
export CI_RUN_ID=$GITHUB_RUN_ID

bin/sliced-rspec.rb 1 3                    # slice 1 of 3 (1-based)
bin/sliced-rspec.rb 1 3 --dry-run          # show assigned files, don't run
bin/sliced-rspec.rb 1 3 --fail-fast        # extra options are passed to rspec
bin/sliced-rspec.rb --zero-ci-index 0 3    # 0-based index (converted to 1-based)
CI_NODE_INDEX=1 CI_NODE_TOTAL=3 bin/sliced-rspec.rb
find spec/models -name "*_spec.rb" | bin/sliced-rspec.rb 1 3 --stdin
```

Without extra rspec options, `--format progress` is used.

Output:

```
Slice 1/3: 18/54 files ~2m15s http://host:3000/myapp/a1b2c3d4e5f6a7b8/slices/1
rspec spec/test_120s_01_spec.rb spec/test_15s_01_spec.rb ...
...
Timings reported: 18 files 2m13s
```

## Environment

| Variable | Description |
|---|---|
| `TEST_DISTRIBUTOR_URL` | Server URL, e.g. `http://host:3000`. |
| `TEST_DISTRIBUTOR_TOKEN` | Project API key (`Authorization: Bearer`). |
| `CI_RUN_ID` | Shared by all workers of one CI run. Defaults to `local-<timestamp>`. |
| `CI_NODE_INDEX` / `CI_NODE_TOTAL` | Slice index (1-based) and total, alternative to positional args. |
| `CI_RUNNER_URL` | Optional link to the CI job, shown in the slice UI. |

`CI_RUN_ID` on GitHub Actions:

- `${{ github.run_id }}`: stable across re-runs, so a re-run gets the same files (and enables flaky detection).

## GitHub Actions

See [`.github/workflows/rspec.yml`](.github/workflows/rspec.yml): matrix of 3 slices, plus a step that resolves `CI_RUNNER_URL` (link to the CI job in the slice UI) via the GitHub API.

## Demo suite

`spec/` contains fake tests that only `sleep`, to show the balancing:

- 5s, 15s, 30s, 60s and 120s files;
- `*_failed_*`: always fail;
- `*_flaky_*`: fail randomly, re-run the job to see flaky detection in the UI;
- a deeply nested directory to check long paths in the UI.

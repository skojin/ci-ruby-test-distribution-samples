# CI Ruby Test Distribution Samples

Client samples for [Test Distributor](https://github.com/skojin/test-distributor), an open-source, self-hosted alternative to [Knapsack](https://github.com/knapsackpro/knapsack). It splits test files across parallel CI workers by recorded timings, so every worker finishes at about the same time, and detects flaky tests on CI re-runs.

Each integration example lives in its own branch: one per framework and approach (standalone script, rake task, …). `master` holds only this overview.

## Branches

| Branch | Framework | Approach |
|---|---|---|
| [`rspec-slice`](https://github.com/skojin/ci-ruby-test-distribution-samples/tree/rspec-slice) | RSpec | Standalone script `bin/sliced-rspec.rb` (CLI + RSpec formatter) and a GitHub Actions workflow. |

Each branch is a self-contained example: client scripts, CI workflow and a demo test suite with fake tests of different durations to show the balancing.

## How a client works

1. Collect all test files.
2. `POST /api/slice` with the file list, `slice_index`, `slice_total` and a shared `run_id`. The server returns the files for this worker.
3. Run only those files.
4. `POST /api/timings` with per-file durations (and failed files, for flaky detection).

Send request bodies gzip-compressed (`Content-Encoding: gzip`). File lists compress well (e.g. 34 KB of JSON → ~2 KB), so the request fits in the first TCP window: on GitHub-hosted runners this cut `/api/slice` from 120–170 ms to 3–22 ms.

See the [server README](https://github.com/skojin/test-distributor#api) for the API.

## RSpec quick start

From the `rspec-slice` branch, copy `bin/sliced-rspec.rb` into your project and run:

```bash
export TEST_DISTRIBUTOR_URL=http://host:3000
export TEST_DISTRIBUTOR_TOKEN=secret123
export CI_RUN_ID=$GITHUB_RUN_ID

bin/sliced-rspec.rb 1 3              # slice 1 of 3 (1-based)
bin/sliced-rspec.rb 1 3 --dry-run    # show assigned files only
bin/sliced-rspec.rb --zero-ci-index 0 3
find spec/models -name "*_spec.rb" | bin/sliced-rspec.rb 1 3 --stdin
```

Output:

```
Slice 1/3: 18/54 files ~2m15s http://host:3000/myapp/a1b2c3d4e5f6a7b8/slices/1
rspec spec/test_120s_01_spec.rb spec/test_15s_01_spec.rb ...
...
Timings reported: 18 files 2m13s
```

GitHub Actions matrix:

```yaml
strategy:
  fail-fast: false
  matrix:
    ci_node_total: [3]
    ci_node_index: [1, 2, 3]
steps:
  - name: Run RSpec
    run: bin/sliced-rspec.rb ${{ matrix.ci_node_index }} ${{ matrix.ci_node_total }}
    env:
      TEST_DISTRIBUTOR_URL: ${{ secrets.TEST_DISTRIBUTOR_URL }}
      TEST_DISTRIBUTOR_TOKEN: ${{ secrets.TEST_DISTRIBUTOR_TOKEN }}
      CI_RUN_ID: ${{ github.run_id }}
```

Full details are in the branch.

## Adding an example

New framework or another way to integrate (e.g. a rake task instead of a script) goes into a new branch. An example needs:

- a runner that requests a slice and runs it;
- a reporter that sends per-file timings after the run;
- a CI workflow and a small demo test suite.

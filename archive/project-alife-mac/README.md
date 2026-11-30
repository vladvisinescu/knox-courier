# Project A-Life Mac adapter

This is the retired Mac A-Life client for Knox Courier 0.4.1. It is bound to
`/Users/visinescu/PZ-Instances/Project-ALife-Mac` and uses the repository's CLI
and mailbox validator with a local transport. The live installation was removed
on 2026-11-30.

Run its offline tests from the repository root. They use temporary fixture
directories and exercise the binding and receipt checks.

```sh
PYTHONDONTWRITEBYTECODE=1 python3 archive/project-alife-mac/test_local_adapter.py
```

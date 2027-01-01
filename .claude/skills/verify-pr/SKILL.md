---
name: verify-pr
description: Verify a game PR on the Mac and report the results
---
Verify PR $ARGUMENTS:
1. Check out the PR head in a worktree and record the commit hash.
2. Run `rake reference:check`, then the repo's smoke, web and server checks.
3. Inspect any picture differences and decide whether each is intended. Compare with main before blaming the PR.
4. Measure frame times only when no other session is using the GPU. Repeat suspicious results.
5. If reference pictures must change, show the differences and ask before pushing.
6. Update the PR description and read it back.
7. Report passes, failures, untested platforms and anything unpushed.
EOF


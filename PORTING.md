# Portability Notes

`ralph-loop` targets macOS and Linux. This file is only for platform-specific behavior that is easy to miss during setup or validation.

## Install Shape
- binaries in `~/bin`
- runtime assets in `~/.ralph/tool/{templates,lib,scripts}`
- release version in `~/.ralph/tool/VERSION`

## Platform-Specific Notes
- macOS and Linux hash-tool differences are handled in `hash_path` and `checksum_file`.
- Installer copy logic avoids `cp -a` assumptions and falls back to `cp -R -p` when `rsync` is unavailable.
- `python3` is part of the practical baseline because strict `--load-prd` validation depends on it.
- Docker worktree handling relies on mounting resolved git metadata paths when `.git` is a file.

## Validation
- Run `bin/ralph-install`
- Run `ralph-run --setup-only` in a sample repo or worktree
- Run `ralph-run --doctor`
- Run `bash tests/run-all.sh`
- Run `bash scripts/smoke-test.sh`

# Hermes in Distrobox

Run Hermes Agent in Ubuntu 24.04 with Docker and Distrobox on Linux.
Hermes keeps its files in `~/Distrobox/hermes` and can run host commands
and control the host Docker daemon. Treat it as having full host access.

```sh
./manage create
./manage check
hermes
```

Keep this directory in place. `~/.local/bin/hermes` links to the launcher here.

The first setup uses `qwen4` at `http://127.0.0.1:8080/v1`. To change those
defaults, set `INFERENCE_MODEL` and `INFERENCE_URL` before `./manage create`.

Use `./manage sync` to reapply setup or `./manage update` to update Hermes.
For the optional Conduit app, run `./manage desktop install` and open
**Conduit (Hermes)**. Run `./manage help` for all commands.

For development, run `make setup` for Git hooks and `make check` for offline checks.

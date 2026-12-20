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

## Setup details

`./manage configure` reapplies the local wiring of a bootstrapped box: the model
URL, default model and aliases, the speech and image endpoints, and the memory
provider. It overwrites them with the current environment values, so repeat
your `INFERENCE_*`, `MEMORY_*` and other overrides (see `./manage help`) on
each call, or they fall back to the defaults. The inference server has to be
reachable, because the memory setup probes the embedding endpoint. A
non-loopback `INFERENCE_URL` must be HTTPS (a memory plugin rule); the
loopback default works as is.

Memory is the `qdrant-memory` plugin. Extraction runs on the session model,
and embeddings come from `MEMORY_EMBED_MODEL` with `MEMORY_EMBED_DIM`
dimensions (`embed` and `384` by default). Change both together.

If the first setup stops early, finish it with `./manage sync`. It resumes
the configuration, clears the pending marker and installs the launcher.

# Security

Telamisu is a **localhost tool for one person's own machine**. That shapes every answer below.

## What the design assumes

* The sidecar binds to `127.0.0.1` only and listens for plain HTTP. There is **no authentication,
  no session and no TLS** — the loopback interface is the trust boundary. Anyone or anything that
  can open a TCP connection to that port on that machine can start renders, read files under the
  output and upload folders and stop the engine.
* CORS is deliberately `Access-Control-Allow-Origin: *`, because the page is opened from a
  `file://` or `http://localhost` origin and needs to call the sidecar and the engine directly.
  This is not a substitute for a network boundary: it just means any page you have open *on this
  machine* can talk to the sidecar. Do not browse untrusted sites while the tool is running if
  that worries you, and stop the sidecar when you are done with it.
* `GET /local/file?path=` streams a local media file for preview. It is restricted to media
  extensions and refuses non-loopback callers, but it *is* a file read: treat the port as your
  credentials.
* Nothing is uploaded anywhere. Uploads land in `%TELA_HOME%\uploads\`, renders in
  `%TELA_HOME%\output\`, and both are yours.

## Do not

* Do not port-bind this to `0.0.0.0`, a LAN interface or a tunnel (ngrok, Cloudflare Tunnel, SSH
  reverse tunnel to a shared host) without putting an authenticating reverse proxy in front of it.
  The tool has no concept of a user, so a reachable port equals a fully controlled machine — the
  sidecar spawns `tela.exe` and `ffmpeg`.
* Do not run it on a shared or multi-user account.
* Do not commit anything from the working folders. `.gitignore` already excludes `bin/`,
  `models/`, `output/`, `spill/`, `uploads/`, `downloads/`, `logs/`, weights, executables and the
  Photoshop source; CI fails a build that adds them anyway. A rendered frame can contain a face, a
  screen or a document you were given — that is exactly why output never belongs in git.
* Do not paste an API key into `hub/`, a workflow JSON or a prompt preset. Nothing in this project
  needs one. If you add a feature that talks to a paid API, read the key from an environment
  variable and add it to `.gitignore`'s `.env`.

## Reporting a vulnerability

Open a [private security advisory](https://github.com/knc-art/web-tela-telamisu/security/advisories/new)
rather than a public issue, so people running this have time to update first. Include: what you
did, what happened, the port and profile you were running, and the last 20 lines of
`%TELA_HOME%\logs\telamisu-hub.log` (check for paths you would rather not share).

Expect an acknowledgement within a week. There is no paid support behind this; it is a hobby
project maintained on a personal machine, and that is also the honest limit of what a "fix" can
promise.

## What is out of scope

Anything about the Tela engine itself, its HTTP API or its weights is a question for the engine's
own author — Telamisu ships none of it. Vulnerabilities in a model file, in ComfyUI or in the
engine should be reported upstream, though a private advisory here is welcome too if the attack
runs through Telamisu's use of them.

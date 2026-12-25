# Coop

![screenshot](screenshot.png)

A small web interface for running a homelab on rootless Podman. Coop manages Quadlet container units, podman
secrets and HTTPS sites behind Caddy, shows how the server is doing, and comes with Clippy, an assistant that can
set up and repair services for you, with your approval for every change.

It is written in Ada with [TurboAda](https://github.com/AdaDoom3/TurboAda) and the
[Sparrow](https://github.com/michael-hardeman/sparrow-turboada) library, renders pages on the server with
Mustache templates and htmx, and looks like an office computer from 1998.

## Features

- **Units.** List every Quadlet unit (containers, pods, networks, volumes, images, builds and kube) with its
  state. Create, edit, start, stop, restart and delete units, and read their logs. Unit files are checked with
  Quadlet before they are saved, and missing volume folders under `$COOP_VOLUMES` or inside an existing folder of
  the data drive are created. A unit that fails shows a red error icon with the reason, taken from its journal.
- **Image updates.** Images are pinned by digest (`Image=NAME:TAG@sha256:...`) and never updated automatically.
  Every six hours Coop asks each registry what a unit's tracked tag points at now, and the units page shows
  "Update" under any unit whose pin is behind, and "Not pinned" under any image without a digest. The tracked tag
  is `X-Coop-Track=` under `[Unit]` (such as `latest`, or a major version like `15`), or else the tag in `Image=`.
  Nothing is pulled or changed: to update, read the release notes, write the new digest and restart the unit.
  Clippy sees waiting updates in `list_units` and can apply one when you ask, protected units included.
- **Audit trail.** Every message to Clippy, every tool it asks for or runs (with full arguments and why it was
  allowed), every Allow or Deny and every reply is one journal line starting with `clippy`. The journal belongs to
  journald, so Coop cannot change or delete it: `coop-journal --grep " clippy (user|said|tool)"`.
- **Secrets.** Create, replace and delete podman secrets. Values can be written but are never shown again,
  neither to you nor to Clippy. Each secret lists the units that use it.
- **Sites.** Give a service a name such as `https://immich.home.arpa`. Coop writes the Caddyfile and reloads
  Caddy, and offers Caddy's root certificate for download so your devices trust the local HTTPS.
- **Performance.** A Task Manager style page with CPU, memory, disk and network graphs, mounted drive usage,
  uptime, load, temperature and per-container CPU and memory. It updates every two seconds.
- **Clippy.** A chat assistant backed by any OpenAI compatible API. It can read units, logs,
  sites and secret names, search registries, list image tags, inspect images and read their documentation.
  Anything that changes the server waits for you to approve it:

  | Tools | Approval |
  |---|---|
  | `list_units`, `read_unit`, `unit_logs`, `list_secrets`, `list_sites`, `search_images`, `list_tags`, `inspect_image`, `image_docs`, `show_page` | none, read only |
  | `create_unit`, `write_unit`, `start_unit`, `stop_unit`, `restart_unit`, `set_site`, `remove_site` | asked; "Always for this unit" covers only that unit, never a protected one, and ends as soon as Clippy reads a log, a unit, the unit list or anything about an image |
  | `delete_unit` | asked every time |

  Before asking, Coop checks what Clippy wants to do and refuses outright, whatever anyone approves: commands on
  the host (`Exec*=` under `[Service]`), keys outside an allow-list, mounts other than the unit's own
  `${COOP_VOLUMES}/NAME`, a named volume or the `COOP_SHARED` folders, host networking or joining another
  container's network, host ports below 1024 or 8080, images without a digest, tunnel, remote-shell and
  container-manager images, secrets another unit uses, `.build` and `.kube` units, and any change, stop, restart or
  deletion of a `COOP_PROTECTED` unit. A protected unit that is failing can be repaired: Clippy may then change
  and restart it (never stop or delete it), the checks above still apply to every new line, and you are asked
  every time, whatever you allowed before. A working protected unit can be updated: when the update check has found a
  newer image for its tracked tag, Clippy may change its `Image=` line to exactly that digest, nothing else in the
  file, and Coop saves it and restarts the unit in one step, asking you every time. Lines already in a unit are not checked again. You can still make any of
  these changes yourself on a unit's page. The approval shows the lines that change above the whole file.
  `tests/redteam` holds adversarial conversations that check this.

  Clippy is also given a server guide (see `COOP_GUIDE`) describing your machines, people, folder layout and
  conventions, so it puts data in the right place and tells you when a change needs your system configuration.

## Requirements

- Linux with systemd, running Coop as a user service (lingering enabled so it starts at boot).
- Rootless Podman with Quadlet.
- A Caddy container named `caddy` for the sites page.
- OpenSSL, and SQLite for accounts, where the dynamic linker finds them (set `LD_LIBRARY_PATH` if needed), and
  `curl` and `skopeo` for Clippy's image tools.
- [TurboAda](https://github.com/AdaDoom3/TurboAda) to build.

## Building and running

```sh
git clone --recurse-submodules <coop-repository-url> ~/src/coop
cd ~/src/coop
ta -P coop.gpr
./run.sh
```

Coop listens on `0.0.0.0:8080`. `run.sh` creates a session key on first start, so people stay logged on across
restarts.

In production, run Coop as a systemd user service of a dedicated `coop` service user, which also owns every
container, from an install in `/opt/coop` that it can read but not change. To deploy a change:

```sh
make deploy        # build, install to /opt/coop, restart the service (asks for sudo)
make install PREFIX=/somewhere/else   # install elsewhere
```

Templates are read once at startup, so template changes need the restart too, unless `COOP_RELOAD_TEMPLATES=on`
makes Coop read them again for every page while you work on them. Files in `public/` are served directly and change
immediately.

## Accounts

Every page except the log-on page needs an account. Accounts live in a SQLite database (`coop.db`, see
`COOP_DATABASE`), with passwords hashed with Argon2id. Manage them on the server:

```sh
~/src/coop/run.sh account NAME            # create an account, or change its password
~/src/coop/run.sh account NAME --remove   # delete it
```

Changing a password or removing an account logs that account off everywhere, and anyone who leaves Coop alone
for `COOP_IDLE_MINUTES` (30) is logged off; pages that refresh themselves do not count as use. After five wrong passwords in a
row from one address, Coop accepts one try every ten seconds from it. Behind Caddy the address is the one Caddy
puts in `X-Forwarded-For`; that header is trusted only on connections from the server itself, so anyone reaching
port 8080 directly cannot claim another address.

## Configuration

Everything is set through environment variables; the defaults suit a single user's homelab.

| Variable | Default | Purpose |
|---|---|---|
| `COOP_ROOT` | unset | Folder holding Coop's data. When set, settings live in `$COOP_ROOT/config` |
| `COOP_VOLUMES` | `~/volumes` | Folder of container data; Caddy's files are in `$COOP_VOLUMES/caddy` |
| `COOP_DATA` | the folder above `COOP_ROOT` | Data drive: a missing `Volume=` folder inside one of its existing folders is created when a unit is saved |
| `COOP_UNITS` | `~/.config/containers/systemd` | Where unit files are read and written |
| `COOP_SITES` | `config/sites` | The list of sites, one `NAME PORT` per line |
| `COOP_GUIDE` | `config/server.md` | Server guide given to Clippy, up to 32 KB |
| `COOP_DATABASE` | `$COOP_ROOT/coop.db` | SQLite database of accounts; `config/coop.db` without `COOP_ROOT` |
| `COOP_SESSION_KEY_FILE` | `config/session.key` | Key that signs session cookies |
| `COOP_API_KEY_FILE` | `config/api.key` | API key for Clippy; Clippy is switched off without it, `COOP_BASE_URL` and `COOP_MODEL` |
| `COOP_PROVIDER` | `openai` | API style; any OpenAI compatible service |
| `COOP_BASE_URL` | none | API address, such as `https://api.example.com/v1` |
| `COOP_MODEL` | none | Model name |
| `COOP_DOMAIN` | `home.arpa` | Domain added to site names |
| `COOP_DNS_ADDRESS` | none | The server's LAN address, shown on the sites page as the DNS server to use |
| `COOP_CADDY_DIR` | `$COOP_VOLUMES/caddy` | Caddy's folder, with the Caddyfile in `etc/` |
| `COOP_CADDY_NAME` | `caddy` | Name of the Caddy container |
| `COOP_MOUNTS` | `/ /srv/nas` | Mounted drives shown on the performance page |
| `COOP_QUADLET` | `/usr/libexec/podman/quadlet` | Quadlet, used to check unit files |
| `COOP_SKOPEO` | `skopeo` | Skopeo, used to inspect images |
| `COOP_SHARE` | `.` | Folder holding `templates/` and `public/` |
| `COOP_RELOAD_TEMPLATES` | off | `on` reads the templates again for every page, for development |
| `COOP_PROTECTED` | `caddy.container pihole.container vaultwarden.container gluetun.container forgejo.container` | Units Clippy can read but never change, stop, restart or delete |
| `COOP_SHARED` | `/srv/nas/media /srv/nas/family/images` | Folders outside `$COOP_VOLUMES` that Clippy may mount into a unit |
| `COOP_IDLE_MINUTES` | `30` | Minutes without use before a person is logged off |
| `HOST`, `PORT` | `0.0.0.0`, `8080` | Address to listen on |

`config/` above means `$COOP_ROOT/config` when `COOP_ROOT` is set, and `~/.config/coop` otherwise.

## Layout

```
coop.gpr                  project file
run.sh                    starts Coop: session key, skopeo, OpenSSL
src/
  coop.adb                routes
  coop_pages              page handlers and template bindings
  coop_units              unit files, states, failures, Quadlet checks
  coop_secrets            podman secrets
  coop_sites              sites and the Caddyfile
  coop_health             performance sampling
  coop_assistant          Clippy: conversation, rules and approvals
  coop_tools              Clippy's tools
  coop_images             registry search, tags, inspection and docs
  coop_provider, coop_openai, coop_chat, coop_json
                          the chat API client
  coop_commands           running programs without a shell
  coop_accounts           accounts in SQLite, password checks
  coop_settings           where settings files live
templates/                Mustache templates
public/                   CSS, htmx, Clippy's animations
vendor/sparrow-turboada   the Sparrow library, a git submodule
```

## Code style

Coop follows the Sparrow library's style: aligned declarations, `Str` and Sparrow's helpers rather than
`String`, upper-case constants, and no comments. JavaScript is kept to htmx and Clippy's animations.

## Credits

- [htmx](https://htmx.org), see `public/htmx/LICENSE`.
- [clippy.js](https://github.com/pithings/clippy), Copyright (c) 2012 Fireplace, Inc - 2017 Pooya Parsa, MIT
  licence, see `public/clippy/LICENCE.md`.

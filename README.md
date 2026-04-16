# Docker Update Script

Interactive TUI script to selectively pull and restart Docker Compose services.

## Purpose
This is built for my personal use case and folder setup. I was tired of 'cd'ing into every subfolder and running docker compose pull and then restarting each container. So this does that on a selective basis.

## Requirements

- Docker (with Compose V2 plugin)
- [`gum`](https://github.com/charmbracelet/gum) — installed automatically if missing

## Usage

```bash
./update.sh <path-to-compose-dir>
```

The target directory should contain subfolders, each with a `docker-compose.yml`:

```
compose/
├── service-a/
│   └── docker-compose.yml
└── service-b/
    └── docker-compose.yml
```

Any subfolder containing a `Dockerfile` is automatically skipped — locally-built images can't be pulled from Docker Hub.

## Workflow

1. Select which services to pull
2. Pulls run with live status and error output per service
3. Select which pulled services to restart (all pre-selected by default)
4. Services are brought up with `docker compose up -d`

## Permissions

If you see a Docker socket permission error, add your user to the `docker` group:

```bash
sudo usermod -aG docker $USER
newgrp docker
```

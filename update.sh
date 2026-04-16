#!/usr/bin/env bash
# Usage: ./update.sh <path-to-compose-dir>
set -uo pipefail

TARGET_DIR="${1:-}"

# Install gum function
install_gum() {
    echo "gum is required but not installed."
    read -rp "Install gum now? [y/N] " answer
    [[ "${answer,,}" == "y" ]] || { echo "Aborted."; exit 1; }

    if command -v apt-get &>/dev/null; then
        sudo mkdir -p /etc/apt/keyrings
        curl -fsSL https://repo.charm.sh/apt/gpg.key \
            | sudo gpg --dearmor -o /etc/apt/keyrings/charm.gpg
        echo "deb [signed-by=/etc/apt/keyrings/charm.gpg] https://repo.charm.sh/apt/ * *" \
            | sudo tee /etc/apt/sources.list.d/charm.list > /dev/null
        sudo apt-get update -qq && sudo apt-get install -y gum
    elif command -v dnf &>/dev/null; then
        echo "[charm]
name=Charm
baseurl=https://repo.charm.sh/yum/
enabled=1
gpgcheck=1
gpgkey=https://repo.charm.sh/yum/gpg.key" | sudo tee /etc/yum.repos.d/charm.repo > /dev/null
        sudo dnf install -y gum
    elif command -v pacman &>/dev/null; then
        sudo pacman -S --noconfirm gum
    elif command -v brew &>/dev/null; then
        brew install gum
    else
        echo "Unsupported package manager. Install gum manually: https://github.com/charmbracelet/gum"
        exit 1
    fi
}

# Install gum if not installed already
if ! command -v gum &>/dev/null; then
    install_gum
fi


# Helper functions to ditate the text color
err()  { gum style --foreground 196 "$*"; }
warn() { gum style --foreground 214 "$*"; }
ok()   { gum style --foreground 82  "$*"; }
info() { gum style --foreground 212 "$*"; }

# Run a docker compose command under a gum spinner, capturing stderr for display.
# Returns the exit code of the docker compose command.
# The bash -c wrapper is required because gum spin only captures its direct
# child's exit code; stderr must be redirected inside the subshell.
run_compose() {
    local svc="$1" compose_file="$2" cmd="$3"
    local err_out
    err_out="$(mktemp)"

    if gum spin --spinner dot --title "$svc: $cmd" -- \
            bash -c "docker compose -f '$compose_file' $cmd 2>'$err_out'"; then
        ok "  $svc: done."
        rm -f "$err_out"
        return 0
    else
        err "  $svc: $cmd failed:"
        warn "$(cat "$err_out")"
        rm -f "$err_out"
        return 1
    fi
}


# Docker check function
# Used to make sure that the user running has access to the docker socket
check_docker() {
    local docker_err
    docker_err="$(docker info 2>&1 || true)"
    if echo "$docker_err" | grep -qi "permission denied"; then
        err "Permission denied accessing Docker socket."
        warn "Add your user to the docker group and re-login:"
        gum style --foreground 255 "  sudo usermod -aG docker $USER"
        warn "Or run this script with sudo."
        exit 1
    elif ! docker info &>/dev/null 2>&1; then
        err "Cannot connect to Docker:"
        warn "$docker_err"
        exit 1
    fi
}

# Run docker check function
check_docker

# If no argument is given
if [[ -z "$TARGET_DIR" ]]; then
    echo "Usage: $0 <path-to-compose-dir>"
    exit 1
fi

# If the arg isn't found
if [[ ! -d "$TARGET_DIR" ]]; then
    err "Not a directory: '$TARGET_DIR'"
    exit 1
fi


# Discover eligible services
declare -a services=()

# While loop through subfolder(s) within arg folder
while IFS= read -r -d '' compose_file; do
    dir="$(dirname "$compose_file")"
    # Subfolder(s) with a Dockerfile anywhere inside are locally-built images — skip them
    find "$dir" -name "Dockerfile" -print -quit | grep -q . && continue
    services+=("$(basename "$dir")")
done < <(find "$TARGET_DIR" -mindepth 2 -maxdepth 2 -name "docker-compose.yml" -print0 | sort -z)

# No docker-compose.yml files found in subfolder(s), exit
if [[ ${#services[@]} -eq 0 ]]; then
    err "No eligible services found in '$TARGET_DIR'."
    exit 0
fi


# Phase 1: select container(s) and pull
gum style --border normal --border-foreground 212 --padding "0 1" "Docker Update"
info "Select containers to pull:"

# Get input
mapfile -t to_pull < <(
    printf '%s\n' "${services[@]}" \
    | gum choose --no-limit --header "Space to toggle, Enter to confirm"
)

# Exit, no containers selected
if [[ ${#to_pull[@]} -eq 0 ]]; then
    warn "Nothing selected. Exiting."
    exit 0
fi

declare -a pulled=()

# Loop through and pull selected containers
for svc in "${to_pull[@]}"; do
    info "Pulling $svc..."
    if run_compose "$svc" "$TARGET_DIR/$svc/docker-compose.yml" "pull"; then
        pulled+=("$svc")
    fi
done

# Output container(s) failed to pull
if [[ ${#pulled[@]} -lt ${#to_pull[@]} ]]; then
    err "$((${#to_pull[@]} - ${#pulled[@]})) service(s) failed to pull."
fi

# No containers pulled, exit
if [[ ${#pulled[@]} -eq 0 ]]; then
    warn "No services pulled successfully. Exiting."
    exit 1
fi


# Phase 2: select container(s) and restart
info "Select containers to restart:"

# Get input
mapfile -t to_restart < <(
    printf '%s\n' "${pulled[@]}" \
    | gum choose --no-limit \
        --header "Space to toggle, Enter to confirm" \
        --selected "$(IFS=,; echo "${pulled[*]}")"
)

# Exit, no containers selected
if [[ ${#to_restart[@]} -eq 0 ]]; then
    warn "No containers selected for restart. Done."
    exit 0
fi

declare -a restarted=()

# Loop through and restart selected containers
for svc in "${to_restart[@]}"; do
    info "Restarting $svc..."
    if run_compose "$svc" "$TARGET_DIR/$svc/docker-compose.yml" "up -d"; then
        restarted+=("$svc")
    fi
done


# Output summary of work done (errors or not)
if [[ ${#restarted[@]} -lt ${#to_restart[@]} ]]; then
    gum style --border normal --border-foreground 196 --padding "0 1" \
        "Done with errors. $(( ${#to_restart[@]} - ${#restarted[@]} )) service(s) failed to restart."
else
    gum style --border normal --border-foreground 82 --padding "0 1" "All done!"
fi

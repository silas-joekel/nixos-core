#!/usr/bin/env bash
set -euo pipefail

PUBLIC_MODULES=(gnome common web-dev dev gaming virtualisation)
TEMPLATE_DIR="${TEMPLATE_DIR:-/etc/nixos/templates}"
if [[ ! -d "$TEMPLATE_DIR" ]]; then
    TEMPLATE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/templates"
fi

usage() {
    cat <<'EOF'
Usage:
  install-backend install --answers FILE
  install-backend disks
  install-backend network-status
  install-backend ensure-key USER HOST
  install-backend key-info
  install-backend check-auth PROVIDER BASE_URL
  install-backend configure-git EMAIL NAME
  install-backend lookup --repo-url URL --dest DIR
  install-backend lookup --local --dest DIR
EOF
}

die() {
    echo "ERROR: $*" >&2
    exit 1
}

# writeShellApplication puts a non-setuid sudo first on PATH. Use the NixOS wrapper.
if [[ -x /run/wrappers/bin/sudo ]]; then
    sudo() {
        /run/wrappers/bin/sudo "$@"
    }
fi

encrypt_enabled() {
    [[ "${ENCRYPT:-true}" == "true" || "${ENCRYPT:-true}" == "1" || "${ENCRYPT:-true}" == "yes" ]]
}

encrypt_nix() {
    if encrypt_enabled; then
        echo true
    else
        echo false
    fi
}

provider_base_url() {
    case "$1" in
        GitHub) echo "github.com" ;;
        GitLab) echo "gitlab.com" ;;
        Bitbucket) echo "ssh.bitbucket.org" ;;
        *) die "Unknown Git provider: $1" ;;
    esac
}

auth_pattern() {
    case "$1" in
        GitHub) echo "successfully authenticated" ;;
        GitLab) echo "Welcome to GitLab" ;;
        *) echo "logged in as|authenticated via ssh key|Shell access is disabled" ;;
    esac
}

load_answers() {
    local file="$1"
    [[ -f "$file" ]] || die "Answer file not found: $file"
    set -a
    # shellcheck disable=SC1090
    source "$file"
    set +a

    OS_USER=${OS_USER:-silas}
    USER_PASS=${USER_PASS:-asdf}
    HOSTNAME=${HOSTNAME:-asdf}
    ENCRYPT=${ENCRYPT:-true}
    DISK_PASS=${DISK_PASS:-}
    MODULES=${MODULES:-}
    PROVIDER=${PROVIDER:-}
    GIT_USER=${GIT_USER:-}
    GIT_EMAIL=${GIT_EMAIL:-}
    GIT_FULLNAME=${GIT_FULLNAME:-}
    DISK=${DISK:-}

    [[ -n "$OS_USER" ]] || die "OS_USER is required"
    [[ -n "$HOSTNAME" ]] || die "HOSTNAME is required"
    [[ -n "$DISK" ]] || die "DISK is required"
    [[ -n "$PROVIDER" ]] || die "PROVIDER is required"
    [[ -n "$GIT_EMAIL" ]] || die "GIT_EMAIL is required"
    [[ -n "$GIT_FULLNAME" ]] || die "GIT_FULLNAME is required"
    [[ -n "$USER_PASS" ]] || die "USER_PASS is required"

    if encrypt_enabled; then
        [[ -n "$DISK_PASS" ]] || die "DISK_PASS is required when encryption is enabled"
    fi

    REPO_NAME="nixos-config-$HOSTNAME"
    HOST_DIR="/tmp/$REPO_NAME"
    if [[ "$PROVIDER" == "Local" ]]; then
        GIT_USER=""
        BASE_URL=""
        REPO_URL="local"
    else
        [[ -n "$GIT_USER" ]] || die "GIT_USER is required"
        BASE_URL=$(provider_base_url "$PROVIDER")
        REPO_URL="git@$BASE_URL:$GIT_USER/$REPO_NAME.git"
    fi
}

list_disks() {
    lsblk -dno NAME,SIZE,TYPE | awk '$3 == "disk" { print $1 " (" $2 ")" }'
}

network_status() {
    local state
    state=$(nmcli -t -f CONNECTIVITY networking connectivity 2>/dev/null || true)
    if [[ "$state" == "full" || "$state" == "limited" ]]; then
        echo online
        return 0
    fi
    if ping -c 1 -W 3 1.1.1.1 >/dev/null 2>&1 || ping -c 1 -W 3 github.com >/dev/null 2>&1; then
        echo online
        return 0
    fi
    echo offline
    return 1
}

ensure_key() {
    local user="$1"
    local host="$2"
    mkdir -p "$HOME/.ssh"
    chmod 700 "$HOME/.ssh"
    if [[ ! -f "$HOME/.ssh/id_ed25519" ]]; then
        ssh-keygen -t ed25519 -f "$HOME/.ssh/id_ed25519" -N "" -C "$user@$host"
    fi
    key_info
}

key_info() {
    [[ -f "$HOME/.ssh/id_ed25519.pub" ]] || die "SSH public key is missing"
    echo "PUBKEY=$(cat "$HOME/.ssh/id_ed25519.pub")"
    echo "FINGERPRINT=$(ssh-keygen -lf "$HOME/.ssh/id_ed25519.pub")"
}

check_auth() {
    local provider="$1"
    local base_url="$2"
    local pattern
    pattern=$(auth_pattern "$provider")
    [[ -f "$HOME/.ssh/id_ed25519" ]] || die "SSH private key is missing"
    local output
    output=$(ssh -i "$HOME/.ssh/id_ed25519" -T -o ConnectTimeout=5 -o StrictHostKeyChecking=no -o BatchMode=yes "git@$base_url" 2>&1 || true)
    grep -Eq "$pattern" <<<"$output"
}

configure_git() {
    git config --global user.email "$1"
    git config --global user.name "$2"
    git config --global init.defaultBranch main
}

detect_modules() {
    local flake_file="$1"
    local module
    for module in "${PUBLIC_MODULES[@]}"; do
        if grep -Eq "^[[:space:]]*nixos-core\\.nixosModules\\.${module}([[:space:]]|$)" "$flake_file"; then
            echo "$module"
        fi
    done
}

apply_public_modules() {
    local flake_file="$1"
    local selected=" ${MODULES} "
    local module
    for module in "${PUBLIC_MODULES[@]}"; do
        if [[ "$selected" == *" $module "* ]]; then
            if grep -q "nixos-core.nixosModules.${module}" "$flake_file"; then
                sed -i -E "s|^[[:space:]]*#?[[:space:]]*(nixos-core\\.nixosModules\\.${module})[[:space:]]*$|        \\1|" "$flake_file"
            else
                sed -i "/nixos-core.nixosModules.core/a\\        nixos-core.nixosModules.${module}" "$flake_file"
            fi
        elif grep -q "nixos-core.nixosModules.${module}" "$flake_file"; then
            sed -i -E "s|^[[:space:]]*#?[[:space:]]*(nixos-core\\.nixosModules\\.${module})[[:space:]]*$|        #\\1|" "$flake_file"
        fi
    done
}

update_disko_import() {
    local flake_file="$1"
    local encrypt_value
    encrypt_value=$(encrypt_nix)
    if grep -q "import ./disko-config.nix" "$flake_file"; then
        sed -i -E "s|\\(import \\./disko-config\\.nix \\{[^}]*\\}\\)|\\(import ./disko-config.nix { device = \"/dev/${DISK}\"; password = null; encrypt = ${encrypt_value}; }\\)|" "$flake_file"
    else
        die "Host flake does not import disko-config.nix"
    fi
}

seed_host_repo() {
    local dest="$1"
    local encrypt_value
    encrypt_value=$(encrypt_nix)
    cp "$TEMPLATE_DIR/disko-config.nix" "$dest/disko-config.nix"
    cp "$TEMPLATE_DIR/host-flake.nix" "$dest/flake.nix"
    sed -i "s/__HOSTNAME__/$HOSTNAME/g" "$dest/flake.nix"
    sed -i "s/__USER__/$OS_USER/g" "$dest/flake.nix"
    sed -i "s/__DISK__/$DISK/g" "$dest/flake.nix"
    sed -i "s/__ENCRYPT__/${encrypt_value}/g" "$dest/flake.nix"
    apply_public_modules "$dest/flake.nix"
}

refresh_host_disk() {
    local dest="$1"
    cp "$TEMPLATE_DIR/disko-config.nix" "$dest/disko-config.nix"
    update_disko_import "$dest/flake.nix"
    apply_public_modules "$dest/flake.nix"
}

lookup_local_repo() {
    local dest="$1"
    if [[ -f "$dest/flake.nix" ]]; then
        echo "STATUS=ready"
        echo "MODULES=$(detect_modules "$dest/flake.nix" | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
        return 0
    fi
    echo "STATUS=missing"
    echo "MODULES="
}

lookup_host_repo() {
    local repo_url="$1"
    local dest="$2"
    rm -rf "$dest"
    if git clone "$repo_url" "$dest"; then
        if [[ ! -f "$dest/flake.nix" ]]; then
            echo "STATUS=empty"
            echo "MODULES="
        else
            echo "STATUS=ready"
            echo "MODULES=$(detect_modules "$dest/flake.nix" | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
        fi
        return 0
    fi
    rm -rf "$dest"
    echo "STATUS=missing"
    echo "MODULES="
}

format_disk() {
    echo "Partitioning /dev/$DISK..."
    local -a disko_args=(
        --mode zap_create_mount
        --argstr device "/dev/$DISK"
        --arg encrypt "$(encrypt_nix)"
    )
    if encrypt_enabled; then
        local old_umask
        old_umask=$(umask)
        umask 077
        printf '%s' "$DISK_PASS" > /tmp/disko_pass
        umask "$old_umask"
        disko_args+=(--argstr password /tmp/disko_pass)
    else
        disko_args+=(--argstr password "")
    fi
    sudo disko "${disko_args[@]}" "$TEMPLATE_DIR/disko-config.nix"
    # Services cannot traverse a private /nix, and nixos-install expects /mnt to be 755.
    sudo chmod 755 /mnt /mnt/nix /mnt/home
}

ensure_host_clone() {
    if [[ -d "$HOST_DIR/.git" ]]; then
        echo "Reusing host repository clone at $HOST_DIR"
        return 0
    fi
    if git clone "$REPO_URL" "$HOST_DIR"; then
        echo "Cloned $REPO_NAME"
        return 0
    fi
    return 1
}

publish_new_repo() {
    git -C "$HOST_DIR" add .
    git -C "$HOST_DIR" commit -m "Initial setup for $HOSTNAME with nix-core modules"
    if [[ "$PROVIDER" == "GitHub" ]]; then
        echo "Creating private GitHub repository..."
        gh repo create "$REPO_NAME" --private --source="$HOST_DIR" --remote=origin --push
    else
        git -C "$HOST_DIR" remote add origin "$REPO_URL"
        git -C "$HOST_DIR" push -u origin main
    fi
}

setup_nix() {
    echo "Detecting hardware..."
    sudo nixos-generate-config --no-filesystems --root /mnt --dir /tmp

    local created_repo=0
    if [[ "$PROVIDER" == "Local" ]]; then
        echo "Using a local host repository. It stays on this machine."
        if [[ -f "$HOST_DIR/flake.nix" ]]; then
            refresh_host_disk "$HOST_DIR"
        else
            mkdir -p "$HOST_DIR"
            seed_host_repo "$HOST_DIR"
        fi
        if [[ ! -d "$HOST_DIR/.git" ]]; then
            git init "$HOST_DIR"
        fi
    elif ! ensure_host_clone; then
        if [[ "$PROVIDER" != "GitHub" ]]; then
            die "Create the private repository $REPO_NAME on $PROVIDER before installing."
        fi
        echo "Host repository $REPO_NAME was not found. Creating a new host config."
        mkdir -p "$HOST_DIR"
        seed_host_repo "$HOST_DIR"
        git init "$HOST_DIR"
        created_repo=1
    elif [[ ! -f "$HOST_DIR/flake.nix" ]]; then
        echo "Repository has no flake.nix. Writing the host template."
        seed_host_repo "$HOST_DIR"
    else
        echo "Refreshing disk config and public modules for $HOSTNAME."
        refresh_host_disk "$HOST_DIR"
    fi

    sudo mv /tmp/hardware-configuration.nix "$HOST_DIR/hardware-configuration.nix"

    # Flakes in a Git repo only see tracked files. Stage before locking.
    git -C "$HOST_DIR" add .
    echo "Writing flake.lock..."
    nix flake lock "$HOST_DIR"

    if [[ "$created_repo" -eq 1 ]]; then
        publish_new_repo
    fi

    git -C "$HOST_DIR" add .
    if ! git -C "$HOST_DIR" diff --cached --quiet; then
        git -C "$HOST_DIR" commit -m "Update hardware, disk, modules, and flake.lock for host '$HOSTNAME'"
        if [[ "$PROVIDER" != "Local" ]]; then
            git -C "$HOST_DIR" push -u origin HEAD
        fi
    else
        echo "Host repository already matches the generated files."
    fi
}

install_nix() {
    echo "Installing NixOS..."
    sudo nixos-install --no-root-passwd --flake "$HOST_DIR#$HOSTNAME"
    local root_pass="$USER_PASS"
    if encrypt_enabled; then
        root_pass="$DISK_PASS"
    fi
    echo "root:$root_pass" | sudo nixos-enter --root /mnt -c "chpasswd"
    echo "$OS_USER:$USER_PASS" | sudo nixos-enter --root /mnt -c "chpasswd"
}

prepare_home() {
    local target_home="/mnt/home/$OS_USER"
    sudo mkdir -p "$target_home"
    sudo mkdir -p "$target_home/.ssh"
    if [[ -f "$HOME/.ssh/id_ed25519" ]]; then
        sudo cp "$HOME"/.ssh/id_ed25519* "$target_home/.ssh/"
    fi
    sudo cp "$HOME/.gitconfig" "$target_home/.gitconfig"
    sudo cp -r "$HOST_DIR" "$target_home/$REPO_NAME"
    sudo chown -R 1000:100 "$target_home"
    sudo chmod 700 "$target_home/.ssh"
    if [[ -f "$target_home/.ssh/id_ed25519" ]]; then
        sudo chmod 600 "$target_home/.ssh/id_ed25519"
    fi
    if [[ -f "$target_home/.ssh/id_ed25519.pub" ]]; then
        sudo chmod 644 "$target_home/.ssh/id_ed25519.pub"
    fi
}

finalize() {
    cd /
    sudo umount -R /mnt || true
    sync
}

run_install() {
    local answers="$1"
    load_answers "$answers"
    configure_git "$GIT_EMAIL" "$GIT_FULLNAME"
    if [[ "$PROVIDER" != "Local" ]]; then
        [[ -f "$HOME/.ssh/id_ed25519" ]] || die "SSH key is missing. Complete Git authentication first."
        check_auth "$PROVIDER" "$BASE_URL" || die "Git authentication failed for $BASE_URL"
    fi

    echo "Starting installation for $HOSTNAME"
    echo "Disk: /dev/$DISK"
    echo "Encryption: $(encrypt_nix)"
    echo "Modules: core${MODULES:+ $MODULES}"
    if [[ "$PROVIDER" == "Local" ]]; then
        echo "Repository: local $REPO_NAME"
    else
        echo "Repository: $REPO_URL"
    fi

    format_disk
    setup_nix
    install_nix
    prepare_home
    finalize
    echo "Installation finished."
}

main() {
    local command="${1:-}"
    shift || true
    case "$command" in
        install)
            [[ "${1:-}" == "--answers" && -n "${2:-}" ]] || die "install requires --answers FILE"
            run_install "$2"
            ;;
        disks)
            list_disks
            ;;
        network-status)
            network_status
            ;;
        ensure-key)
            [[ -n "${1:-}" && -n "${2:-}" ]] || die "ensure-key requires USER HOST"
            ensure_key "$1" "$2"
            ;;
        key-info)
            key_info
            ;;
        check-auth)
            [[ -n "${1:-}" && -n "${2:-}" ]] || die "check-auth requires PROVIDER BASE_URL"
            check_auth "$1" "$2"
            ;;
        configure-git)
            [[ -n "${1:-}" && -n "${2:-}" ]] || die "configure-git requires EMAIL NAME"
            configure_git "$1" "$2"
            ;;
        lookup)
            local repo_url="" dest="" local_lookup=0
            while [[ $# -gt 0 ]]; do
                case "$1" in
                    --repo-url) repo_url="$2"; shift 2 ;;
                    --dest) dest="$2"; shift 2 ;;
                    --local) local_lookup=1; shift ;;
                    *) die "Unknown lookup argument: $1" ;;
                esac
            done
            [[ -n "$dest" ]] || die "lookup requires --dest"
            if [[ "$local_lookup" -eq 1 ]]; then
                lookup_local_repo "$dest"
            else
                [[ -n "$repo_url" ]] || die "lookup requires --repo-url and --dest"
                lookup_host_repo "$repo_url" "$dest"
            fi
            ;;
        ""|-h|--help)
            usage
            ;;
        *)
            usage
            die "Unknown command: $command"
            ;;
    esac
}

main "$@"

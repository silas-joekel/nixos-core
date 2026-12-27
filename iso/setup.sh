#!/usr/bin/env bash
set -e

# --- HELPERS ---
select_option() {
    local prompt="$1"; shift
    printf "%s\n" "$@" | fzf --height 40% --prompt="> $prompt: "
}

# --- FUNCTIONS ---

check_network() {
    if [[ $(select_option "Internetverbindung?" "Bereits aktiv" "Jetzt einrichten (nmtui)") == *"nmtui"* ]]; then
    	nmtui
    fi
}

collect_inputs() {
    # Username & host
    read -p "System-Username [silas]: " OS_USER
    OS_USER=${OS_USER:-"silas"}
    echo -n "User-Passwort eingeben: "
    read -s USER_PASS && echo ""
    USER_PASS=${USER_PASS:-"asdf"}
    read -p "Hostname eingeben: " HOSTNAME
    HOSTNAME=${HOSTNAME:-"asdf"}

    # Disk & encryption password
    select_disk
    echo -n "Festplatten-Passwort (LUKS): "
    read -s DISK_PASS && echo ""
    DISK_PASS=${DISK_PASS:-"asdf"}

    select_modules

    # Git Setup
    PROVIDER=$(select_option "Git-Provider wählen" "GitHub" "GitLab" "Bitbucket")
    
    case $PROVIDER in
        GitHub)  DEF_GIT="silas-joekel"; BASE_URL="github.com" ;;
        GitLab)  DEF_GIT=$OS_USER; BASE_URL="gitlab.com" ;;
        *)       DEF_GIT=""; BASE_URL="ssh.bitbucket.org" ;;
    esac

    if [[ "$PROVIDER" == "Bitbucket" ]]; then
        read -p "Bitbucket Workspace: " GIT_USER
        if [ -z "$GIT_USER" ]; then
            echo "Bitbucket Workspace darf nicht leer sein."
            exit 1
        fi
    else
        read -p "$PROVIDER Username [$DEF_GIT]: " GIT_USER
        GIT_USER=${GIT_USER:-$DEF_GIT}
    fi
    REPO_NAME="nixos-config-$HOSTNAME"
    REPO_URL="git@$BASE_URL:$GIT_USER/$REPO_NAME.git"
    
    DEFAULT_GIT_EMAIL="silas@joekel.info"
    read -p "Git E-Mail für Commits [$DEFAULT_GIT_EMAIL]: " GIT_EMAIL
    GIT_EMAIL=${GIT_EMAIL:-$DEFAULT_GIT_EMAIL}

    read -p "Git Full Name (für Commits) [Silas Jökel]: " GIT_FULLNAME
    GIT_FULLNAME=${GIT_FULLNAME:-Silas Jökel}
}

select_disk() {
    # 1. Wir holen NAME und SIZE, filtern loop und sr (CD-ROM/ISO), 
    # und kombinieren sie pro Zeile (z.B. "sda 31G")
    mapfile -t DISKS < <(lsblk -dno NAME,SIZE,TYPE | grep "disk" | awk '{print $1 " (" $2 ")"}')

    if [ ${#DISKS[@]} -eq 0 ]; then
        echo "❌ Keine Festplatte gefunden!"
        exit 1
    elif [ ${#DISKS[@]} -eq 1 ]; then
        # Nur eine Disk? Direkt nehmen und Klammern/Größe entfernen
        DISK=$(echo "${DISKS[0]}" | awk '{print $1}')
        echo "Nur eine Festplatte gefunden: /dev/$DISK"
    else
        # Auswahl via fzf
        DISK_INFO=$(printf "%s\n" "${DISKS[@]}" | fzf --height 20% --prompt="Ziel-Festplatte wählen: " --layout=reverse)
        # Extrahiere nur den Namen (vor dem ersten Leerzeichen)
        DISK=$(echo "$DISK_INFO" | awk '{print $1}')
    fi

    # Validierung: Falls fzf abgebrochen wurde
    if [ -z "$DISK" ]; then
        echo "Abgebrochen."
        exit 1
    fi
}

select_modules() {
    echo "Optionale Module wählen (TAB für Mehrfachauswahl, ENTER zum Bestätigen):"
    mapfile -t SELECTED_MODULES < <(printf "%s\n" gnome common web-dev gaming | fzf --multi --height 40% --prompt="> Module: " --layout=reverse || true)
}

enable_selected_modules() {
    local flake_file="$1"
    local module
    for module in "${SELECTED_MODULES[@]}"; do
        sed -i "s|#nixos-core.nixosModules.${module}|nixos-core.nixosModules.${module}|" "$flake_file"
    done
}

seed_host_repo() {
    local dest="$1"
    cp /etc/nixos/templates/disko-config.nix "$dest/disko-config.nix"
    cp /etc/nixos/templates/host-flake.nix "$dest/flake.nix"
    sed -i "s/__HOSTNAME__/$HOSTNAME/g" "$dest/flake.nix"
    sed -i "s/__USER__/$OS_USER/g" "$dest/flake.nix"
    sed -i "s/__DISK__/$DISK/g" "$dest/flake.nix"
    enable_selected_modules "$dest/flake.nix"
}

print_summary() {
    echo -e "\n\n📝 ZUSAMMENFASSUNG:"
    echo "----------------------------------------------------"
    echo "-- OS ----------------------------------------------"
    echo "User: $OS_USER"
    echo "User password: ********"
    echo "Hostname: $HOSTNAME"
    echo "Module: core${SELECTED_MODULES[*]:+ ${SELECTED_MODULES[*]}}"
    echo "----------------------------------------------------"
    echo "-- DISK --------------------------------------------"
    echo "Festplatte: /dev/$DISK"
    echo "Festplatten-Password: **********"
    echo "----------------------------------------------------"
    echo "-- Git ---------------------------------------------"
    echo "Provider: $PROVIDER"
    echo "User: $GIT_USER"
    echo "Email: $GIT_EMAIL"
    echo "Name: $GIT_FULLNAME"
    echo "Repository: $REPO_NAME"
    echo "Repo URL: $REPO_URL"
    echo "----------------------------------------------------"
    echo -e "\n"
}

setup_ssh() {
    ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519 -N "" -C "$OS_USER@$HOSTNAME"
    PUBKEY=$(cat ~/.ssh/id_ed25519.pub)
    echo -e "\nSSH-KEY:\n\033[1;32m$PUBKEY\033[0m\n"
}

setup_git() {
    if [[ "$PROVIDER" == "GitHub" ]]; then
        BROWSER=false gh auth login --git-protocol ssh --hostname github.com --scopes write:public_key --skip-ssh-key --web
        gh ssh-key add ~/.ssh/id_ed25519.pub --title "host-$HOSTNAME"
    else
        echo -e "\nSSH-KEY:\n\033[1;32m$PUBKEY\033[0m\n"
        read -p "Hinterlege den Key bei $PROVIDER und drücke ENTER zum Testen..."
    fi

    case $PROVIDER in
        GitHub)  AUTH_PATTERN="successfully authenticated" ;;
        GitLab)  AUTH_PATTERN="Welcome to GitLab" ;;
        *)       AUTH_PATTERN="logged in as|authenticated via ssh key|Shell access is disabled" ;;
    esac

    while ! ssh -i ~/.ssh/id_ed25519 -T -o ConnectTimeout=5 -o StrictHostKeyChecking=no git@$BASE_URL 2>&1 | grep -Eq "$AUTH_PATTERN"; do
        echo "⌛ Warte auf Authentifizierung bei $REPO_URL... (Retry in 5s)"
        sleep 5
    done
    echo "✅ Zugriff gewährt!"

    # Git lokal für die ISO-Session konfigurieren
    git config --global user.email "$GIT_EMAIL"
    git config --global user.name "$GIT_FULLNAME"
    git config --global init.defaultBranch main
}

format_disk() {
    echo "🏗️ Partitioniere /dev/$DISK..."
    echo "$DISK_PASS" > /tmp/disko_pass
    sudo disko --mode zap_create_mount --argstr device "/dev/$DISK" --argstr password "/tmp/disko_pass" /etc/nixos/templates/disko-config.nix
}

setup_nix() {
    # Hardware-Config generieren
    echo "🔍 Erkenne Hardware-Spezifikationen..."
    sudo nixos-generate-config --no-filesystems --root /mnt --dir /tmp

    # Try loading existing git repo for host
    if ! git clone "$REPO_URL" "/tmp/$REPO_NAME"; then
    	echo "Repo for host $HOSTNAME not found."
    	mkdir -p /tmp/$REPO_NAME
        seed_host_repo "/tmp/$REPO_NAME"

        git init "/tmp/$REPO_NAME"
        git -C "/tmp/$REPO_NAME" add .
        git -C "/tmp/$REPO_NAME" commit -m "Initial setup for $HOSTNAME with nix-core modules"
        if [[ "$PROVIDER" == "GitHub" ]]; then
            echo "Creating private GitHub repository..."
            gh repo create "$REPO_NAME" --private --source=/tmp/$REPO_NAME --remote=origin --push
        else
            echo "Lege das private Repository $REPO_NAME bei $PROVIDER an und drücke ENTER..."
            read -r
            git -C "/tmp/$REPO_NAME" remote add origin "$REPO_URL"
            git -C "/tmp/$REPO_NAME" push -u origin main
        fi
    else
    	echo "Repo $REPO_NAME has been cloned successfully."
        if [[ ! -f "/tmp/$REPO_NAME/flake.nix" ]]; then
            echo "Repository enthält keine flake.nix, schreibe Host-Template..."
            seed_host_repo "/tmp/$REPO_NAME"
        fi
    fi

    sudo mv /tmp/hardware-configuration.nix /tmp/$REPO_NAME/hardware-configuration.nix
    
    git -C "/tmp/$REPO_NAME" add .
    git -C "/tmp/$REPO_NAME" commit -m "Update hardware-configuration.nix for host '$HOSTNAME'"
    git -C "/tmp/$REPO_NAME" push
}

install_nix() {
    echo "🚀 Starte finale Installation von NixOS ..."
    sudo nixos-install --no-root-passwd --flake "/tmp/$REPO_NAME#$HOSTNAME"
    echo "root:$DISK_PASS" | sudo nixos-enter --root /mnt -c "chpasswd"
    echo "$OS_USER:$USER_PASS" | sudo nixos-enter --root /mnt -c "chpasswd"
}

confirm_install() {
    read -p "Installation jetzt starten? (Y/n): " CONFIRM
    CONFIRM=${CONFIRM:-"y"}
}

prepare_home() {
    TARGET_HOME="/mnt/home/$OS_USER"
    sudo mkdir -p "$TARGET_HOME"

    # ssh keys
    sudo mkdir -p "$TARGET_HOME/.ssh"
    sudo cp ~/.ssh/id_ed25519* "$TARGET_HOME/.ssh/"

    # git config
    sudo cp ~/.gitconfig "$TARGET_HOME/.gitconfig"

    # Host-Repo kopieren
    sudo cp -r "/tmp/$REPO_NAME" "$TARGET_HOME/$REPO_NAME"

    # Give rights for new home to user
    sudo chown -R 1000:100 "$TARGET_HOME"
    sudo chmod 700 "$TARGET_HOME/.ssh"
    sudo chmod 600 "$TARGET_HOME/.ssh/id_ed25519"
    [ -f "$TARGET_HOME/.ssh/id_ed25519.pub" ] && sudo chmod 644 "$TARGET_HOME/.ssh/id_ed25519.pub"
}

finalize() {
    cd /
    sudo umount -R /mnt
    sync
}

main() {
    # Setup
    check_network
    collect_inputs
    print_summary
    setup_ssh
    setup_git
    
    # Partitioning & Installation
    confirm_install
    if [ "$CONFIRM" == "y" ]; then
    	echo "Installation wird gestartet ..."
    	format_disk
    	setup_nix
    	install_nix
        echo "Installation beendet!"
    else
        echo "Installation abgebrochen!"
    fi
    
    # Copy ssh & repo
    prepare_home
    finalize
}

main


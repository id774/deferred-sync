#!/bin/sh

########################################################################
# install.sh: Install deferred-sync
#
#  Description:
#  This script installs deferred-sync to the target path and sets up
#  necessary configurations including cron jobs, log rotation, and
#  permissions. It also conditionally links external configuration
#  files if requested via --link.
#
#  Author: id774 (More info: https://id774.net)
#  Source Code: https://github.com/id774/deferred-sync
#  License: The GPL version 3, or LGPL version 3 (Dual License).
#  Contact: idnanashi@gmail.com
#
#  Usage:
#      ./install.sh [target_path] [nosudo|--no-sudo|-n] [--link]
#
#  Options:
#      -h, --help       Show this help message and exit.
#      -v, --version    Show the same header information as --help and exit.
#      -u, --uninstall  Remove the default installation components, preserving
#                        logs and backup data.
#      -l, --link       Create symlinks under /etc/cron.config and /etc/cron.exec.
#      -n, --no-sudo    Run without sudo (also accepted as nosudo).
#
#  Notes:
#  - [target_path]: Path to the installation directory
#    (default: /opt/deferred-sync).
#  - Give [target_path] as an absolute path. A relative path is rejected as an
#    unknown option.
#  - [nosudo|--no-sudo|-n]: If specified, the script runs without sudo.
#  - Keep the uninstall target fixed at /opt/deferred-sync to prevent
#    accidental deletion.
#  - Do not remove custom installation targets automatically.
#  - --uninstall preserves /var/log/deferred-sync, /home/backup, and /home/remote.
#
#  Version History:
#  v3.5 2026-09-16
#       Validate uninstall privilege and removal failures with portable rm options.
#  v3.4 2026-09-12
#       Avoid sudo for root, support Solaris cp, and report filesystem failures.
#  v3.3 2026-08-23
#       Improve installer portability and prerequisite command validation.
#  v3.2 2026-07-28
#       Exit with the status of main to follow the common script convention. Return a nonzero
#       status when an unknown option is given. Accept --no-sudo and -n as aliases for nosudo.
#  v3.1 2026-07-11
#       Replace the awk {n,} interval expression in usage() with a portable
#       equivalent, since mawk on some systems matches it incorrectly.
#  v3.0 2025-08-17
#       Add --uninstall and --link options, and make config/exec symlink
#       creation conditional, idempotent, and silent unless modified.
#  v2.5 2025-06-23
#       Unified usage output to display full script header and support common help/version options.
#  v2.4 2025-04-27
#       Add strict error checking for all critical filesystem operations to prevent silent failures.
#       Remove backup restoration logic. Skip copying sync.conf and exclude.conf if they already exist.
#  v2.3 2025-04-23
#       Skip copying to /etc/cron.daily if /etc/cron.d/deferred-sync exists.
#  v2.2 2025-04-22
#       Improve log granularity with [INFO] and [ERROR] tags per execution step.
#  v2.1 2025-03-22
#       Unify usage information by extracting help text from header comments.
#  v2.0 2025-03-17
#       Standardized documentation format and added system checks.
#  [Further version history truncated for brevity]
#  v1.0 2014-06-23
#       Initial release.
#
########################################################################

# Display full script header information extracted from the top comment block
usage() {
    check_commands awk
    awk '
        BEGIN { in_header = 0 }
        /^#+$/ && length($0) >= 10 { if (!in_header) { in_header = 1; next } else exit }
        in_header && /^# ?/ { print substr($0, 3) }
    ' "$0"
    exit 0
}

# Check if required commands are available and executable
check_commands() {
    for cmd in "$@"; do
        cmd_path=$(command -v "$cmd" 2>/dev/null)
        if [ -z "$cmd_path" ]; then
            echo "[ERROR] Command '$cmd' is not installed. Please install $cmd and try again." >&2
            exit 127
        elif [ ! -x "$cmd_path" ]; then
            echo "[ERROR] Command '$cmd' is not executable. Please check the permissions." >&2
            exit 126
        fi
    done
}

# Check if the user has sudo privileges (password may be required)
check_sudo() {
    check_commands sudo
    if ! sudo -v 2>/dev/null; then
        echo "[ERROR] This script requires sudo privileges. Please run as a user with sudo access." >&2
        exit 1
    fi
}

# Set environment variables
set_environment() {
    echo "[INFO] Setting up environment..."
    SCRIPT_PATH=$0
    case "$SCRIPT_PATH" in
        */*) ;;
        *)
            if [ ! -f "$SCRIPT_PATH" ]; then
                SCRIPT_PATH=$(command -v "$SCRIPT_PATH" 2>/dev/null)
            fi
            ;;
    esac
    SCRIPT_HOME=$(CDPATH= cd -P "$(dirname "$SCRIPT_PATH")" 2>/dev/null && pwd)
    if [ -z "$SCRIPT_HOME" ]; then
        echo "[ERROR] Failed to resolve the installer directory." >&2
        exit 1
    fi
    export SCRIPT_HOME

    if [ ! -d "$SCRIPT_HOME/lib/plugins" ]; then
        echo "[ERROR] Missing directory: $SCRIPT_HOME/lib/plugins" >&2
        exit 1
    fi

    case "$(uname)" in
        Darwin) OPTIONS=-pPRv; OWNER=root:wheel ;;
        SunOS)  OPTIONS=-pPR;  OWNER=root:adm ;;
        *)      OPTIONS=-Rvd;  OWNER=root:adm ;;
    esac

    TARGET=${1:-/opt/deferred-sync}

    if [ -n "$2" ]; then
        SUDO=""
        OWNER="$(id -un):$(id -gn)"
    elif [ "$(id -u)" -eq 0 ]; then
        SUDO=""
    else
        SUDO="sudo"
        check_sudo
    fi

    echo "[INFO] Using sudo: ${SUDO:-no}"
    echo "[INFO] Copy options: $OPTIONS"
    echo "[INFO] Owner: $OWNER"
}

# Copy specified components (e.g., exec, config, lib) to the installation
# target directory
deploy() {
    echo "[INFO] Deploying components: $*"
    for item in "$@"; do
        if ! $SUDO cp $OPTIONS "$SCRIPT_HOME/$item" "$TARGET/"; then
            echo "[ERROR] Failed to copy $item to $TARGET." >&2
            exit 1
        fi
    done
}

# Remove existing target directory and recreate it before deploying core
# components
deploy_to_target() {
    echo "[INFO] Deploying to $TARGET."
    if [ -d "$TARGET" ]; then
        if ! $SUDO rm -rf "$TARGET/"; then
            echo "[ERROR] Failed to remove existing $TARGET." >&2
            exit 1
        fi
    fi
    if ! $SUDO mkdir -p "$TARGET/"; then
        echo "[ERROR] Failed to create target directory: $TARGET" >&2
        exit 1
    fi
    deploy exec config lib
}

# Install cron job and copy configuration files to /etc/opt/deferred-sync
# with proper permissions
scheduling() {
    echo "[INFO] Setting up cron and configuration links..."
    if [ -f /etc/cron.d/deferred-sync ]; then
        echo "[INFO] Skipping /etc/cron.daily installation since /etc/cron.d/deferred-sync exists."
    else
        echo "[INFO] Installing to /etc/cron.daily"
        if ! $SUDO cp $OPTIONS "$SCRIPT_HOME/cron/deferred-sync" /etc/cron.daily/deferred-sync; then
            echo "[ERROR] Failed to install to /etc/cron.daily." >&2
            exit 1
        fi
    fi

    if ! $SUDO mkdir -p /etc/opt/deferred-sync; then
        echo "[ERROR] Failed to create /etc/opt/deferred-sync." >&2
        exit 1
    fi

    echo "[INFO] Deploying configuration files..."
    for conf in sync.conf exclude.conf; do
        if [ -f "/etc/opt/deferred-sync/$conf" ]; then
            echo "[INFO] /etc/opt/deferred-sync/$conf already exists. Skipping copy."
        else
            echo "[INFO] Copying $conf to /etc/opt/deferred-sync/"
            if ! $SUDO cp $OPTIONS "$SCRIPT_HOME/config/$conf" "/etc/opt/deferred-sync/$conf"; then
                echo "[ERROR] Failed to copy $conf to /etc/opt/deferred-sync" >&2
                exit 1
            fi
        fi
        if ! $SUDO chown $OWNER "/etc/opt/deferred-sync/$conf"; then
            echo "[ERROR] Failed to change owner of /etc/opt/deferred-sync/$conf." >&2
            exit 1
        fi
        if ! $SUDO chmod 0640 "/etc/opt/deferred-sync/$conf"; then
            echo "[ERROR] Failed to set permissions on /etc/opt/deferred-sync/$conf." >&2
            exit 1
        fi
    done

    create_config_symlinks
}

# Create a safe symlink, where $1 is the source and $2 is the link path
safe_symlink() {
    src="$1"; link="$2"

    # Require source
    if [ ! -e "$src" ]; then
        echo "[INFO] Source not found, skip: $src"
        return 0
    fi

    # Fast path if readlink exists and already correct
    if command -v readlink >/dev/null 2>&1 && [ -L "$link" ]; then
        tgt="$(readlink "$link" 2>/dev/null || echo)"
        if [ "$tgt" = "$src" ]; then
            echo "[INFO] Unchanged: $link -> $src"
            return 0
        fi
    fi

    # Remove only an existing file or symlink. Never remove directories.
    if [ -L "$link" ] || [ -f "$link" ]; then
        ${SUDO:-} rm -f "$link" || { echo "[ERROR] Failed to remove $link" >&2; return 1; }
    elif [ -d "$link" ]; then
        echo "[WARN] $link is a directory. The installer will stop to avoid destructive removal." >&2
        return 1
    fi

    # Create symlink
    if ${SUDO:-} ln -s "$src" "$link"; then
        echo "[INFO] Linked $link -> $src"
    else
        echo "[WARN] Failed to create symlink $link -> $src" >&2
        return 1
    fi
}

# Create config symlinks from /etc/opt/deferred-sync/*.conf to $TARGET/config
create_config_symlinks() {
    dir="$TARGET/config"
    ${SUDO:-} mkdir -p "$dir" || { echo "[ERROR] Failed to create $dir" >&2; exit 1; }

    for conf in sync.conf exclude.conf; do
        src="/etc/opt/deferred-sync/$conf"
        link="$dir/$conf"
        safe_symlink "$src" "$link" || exit 1
    done
}

# Create system-wide config and execution symlinks under /etc/cron.config
# and /etc/cron.exec
link_configs_to_etc() {
    if [ -d /etc/cron.config ]; then
        for conf in sync.conf exclude.conf; do
            src="/etc/opt/deferred-sync/$conf"
            link="/etc/cron.config/$conf"
            safe_symlink "$src" "$link" || exit 1
        done
    fi

    if [ -d /etc/cron.exec ]; then
        src="/opt/deferred-sync/exec/deferred-sync"
        link="/etc/cron.exec/deferred-sync"
        safe_symlink "$src" "$link" || exit 1
    fi
}

# Configure log rotation and create log directory and initial log file with
# proper ownership
logrotate() {
    echo "[INFO] Setting up log rotation..."
    if ! $SUDO cp $OPTIONS "$SCRIPT_HOME/cron/logrotate.d/deferred-sync" /etc/logrotate.d/deferred-sync; then
        echo "[ERROR] Failed to copy logrotate config." >&2
        exit 1
    fi

    if ! $SUDO mkdir -p /var/log/deferred-sync; then
        echo "[ERROR] Failed to create /var/log/deferred-sync." >&2
        exit 1
    fi
    if ! $SUDO touch /var/log/deferred-sync/sync.log; then
        echo "[ERROR] Failed to create /var/log/deferred-sync/sync.log." >&2
        exit 1
    fi
    if ! $SUDO chown $OWNER /var/log/deferred-sync/sync.log; then
        echo "[ERROR] Failed to change owner of /var/log/deferred-sync/sync.log." >&2
        exit 1
    fi
    if ! $SUDO chmod 0640 /var/log/deferred-sync/sync.log; then
        echo "[ERROR] Failed to set permissions on /var/log/deferred-sync/sync.log." >&2
        exit 1
    fi
}

# Create default backup target directories (/home/backup, /home/remote) with
# secure permissions
create_backupdir() {
    echo "[INFO] Creating backup directories..."
    for dir in /home/backup /home/remote; do
        if [ ! -d "$dir" ]; then
            if ! $SUDO mkdir "$dir"; then
                echo "[ERROR] Failed to create $dir." >&2
                exit 1
            fi
        fi
        if ! $SUDO chown $OWNER "$dir"; then
            echo "[ERROR] Failed to change owner of $dir." >&2
            exit 1
        fi
        if ! $SUDO chmod 0750 "$dir"; then
            echo "[ERROR] Failed to set permissions on $dir." >&2
            exit 1
        fi
    done
}

# Run cron, logrotate, and backup directory setup only if the system is Linux
setup_cron() {
    if [ "$(uname -s)" = "Linux" ]; then
        echo "[INFO] Setting up scheduled jobs..."
        scheduling
        logrotate
        create_backupdir
    fi
}

# Apply recursive ownership changes to the installation target directory
set_permission() {
    echo "[INFO] Setting file ownership and permissions..."
    if ! $SUDO chown -R "$OWNER" "$TARGET"; then
        echo "[ERROR] Failed to recursively change ownership of $TARGET." >&2
        exit 1
    fi
}

# Perform full installation routine including environment setup, deployment,
# permission settings, and optional symlinks
install() {
    check_commands cp mkdir chmod chown ln rm id dirname uname touch
    set_environment "$1" "$2"
    deploy_to_target
    [ -n "$1" ] || setup_cron
    [ -n "$2" ] || set_permission
    [ "$3" = "1" ] && link_configs_to_etc
    echo "[INFO] deferred-sync installation completed successfully."
}

# Uninstall the default installation components, preserving logs and backup data
uninstall() {
    check_commands id rm dirname
    echo "[INFO] Uninstalling deferred-sync..."

    TARGET="/opt/deferred-sync"

    if [ "$(id -u)" -eq 0 ]; then
        SUDO=""
    else
        SUDO="sudo"
        check_sudo
    fi

    $SUDO rm -rf "$TARGET" || {
        echo "[ERROR] Failed to remove $TARGET" >&2
        exit 1
    }

    $SUDO rm -rf /etc/opt/deferred-sync || {
        echo "[ERROR] Failed to remove /etc/opt/deferred-sync" >&2
        exit 1
    }

    $SUDO rm -f /etc/cron.daily/deferred-sync || {
        echo "[ERROR] Failed to remove /etc/cron.daily/deferred-sync" >&2
        exit 1
    }

    $SUDO rm -f /etc/logrotate.d/deferred-sync || {
        echo "[ERROR] Failed to remove /etc/logrotate.d/deferred-sync" >&2
        exit 1
    }

    for link in /etc/cron.config/sync.conf /etc/cron.config/exclude.conf /etc/cron.exec/deferred-sync; do
        if [ -L "$link" ]; then
            $SUDO rm -f "$link" || {
                echo "[ERROR] Failed to remove $link" >&2
                exit 1
            }
        fi
    done

    echo "[INFO] deferred-sync uninstalled successfully."
    exit 0
}

# Main entry point of the script
main() {
    TARGET_PATH=""
    NOSUDO=""
    LINK_FLAG=0

    for arg in "$@"; do
        case "$arg" in
            -h|--help|-v|--version)
                usage
                ;;
            -u|--uninstall)
                uninstall
                ;;
            -l|--link)
                LINK_FLAG=1
                ;;
            nosudo|--no-sudo|-n)
                NOSUDO="nosudo"
                ;;
            /*)
                TARGET_PATH="$arg"
                ;;
            *)
                echo "[ERROR] Unknown option: $arg" >&2
                (usage) || return $?
                return 1
                ;;
        esac
    done

    install "$TARGET_PATH" "$NOSUDO" "$LINK_FLAG"
    return 0
}

# Execute main function
main "$@"
exit $?

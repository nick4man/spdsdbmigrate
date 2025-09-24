#!/bin/bash
#
# PostgreSQL Backup Script for Docker Container
# Automated backup solution for PostgreSQL 17 migration environment
#
# Usage: ./backup.sh [database_name] [backup_type]
# backup_type: full, schema, data, custom
#
# Environment Variables:
# - POSTGRES_USER: PostgreSQL username (default: postgres)
# - POSTGRES_PASSWORD: PostgreSQL password
# - POSTGRES_HOST: PostgreSQL host (default: postgres17)
# - POSTGRES_PORT: PostgreSQL port (default: 5432)
# - BACKUP_DIR: Backup directory (default: /backups)
# - BACKUP_RETENTION_DAYS: Days to keep backups (default: 7)

set -euo pipefail

# Configuration
POSTGRES_USER=${POSTGRES_USER:-postgres}
POSTGRES_HOST=${POSTGRES_HOST:-postgres17}
POSTGRES_PORT=${POSTGRES_PORT:-5432}
BACKUP_DIR=${BACKUP_DIR:-/backups}
BACKUP_RETENTION_DAYS=${BACKUP_RETENTION_DAYS:-7}
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
LOG_FILE="$BACKUP_DIR/backup_${TIMESTAMP}.log"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Logging functions
log() {
    echo -e "$(date '+%Y-%m-%d %H:%M:%S') - $1" | tee -a "$LOG_FILE"
}

log_info() {
    log "${BLUE}[INFO]${NC} $1"
}

log_success() {
    log "${GREEN}[SUCCESS]${NC} $1"
}

log_warning() {
    log "${YELLOW}[WARNING]${NC} $1"
}

log_error() {
    log "${RED}[ERROR]${NC} $1"
}

# Function to show usage
show_usage() {
    cat << EOF
PostgreSQL Backup Script for Docker

Usage: $0 [OPTIONS] [DATABASE_NAME] [BACKUP_TYPE]

DATABASE_NAME:
    all         - Backup all databases (default)
    <db_name>   - Backup specific database

BACKUP_TYPE:
    full        - Complete database backup (default)
    schema      - Schema only (no data)
    data        - Data only (no schema)
    custom      - Custom format (compressed)
    globals     - Global objects only (roles, tablespaces)

OPTIONS:
    -h, --help          Show this help message
    -v, --verbose       Verbose output
    -c, --compress      Compress backups (gzip)
    -r, --retention N   Keep backups for N days (default: $BACKUP_RETENTION_DAYS)
    --host HOST         PostgreSQL host (default: $POSTGRES_HOST)
    --port PORT         PostgreSQL port (default: $POSTGRES_PORT)
    --user USER         PostgreSQL user (default: $POSTGRES_USER)

Examples:
    $0                              # Backup all databases (full)
    $0 mydb                         # Backup specific database (full)
    $0 mydb schema                  # Backup database schema only
    $0 all custom                   # Backup all databases in custom format
    $0 -c mydb                      # Backup database with compression
    $0 --retention 14 all           # Backup all with 14-day retention

Environment Variables:
    POSTGRES_PASSWORD               # Required: PostgreSQL password
    BACKUP_DIR                      # Backup directory (default: /backups)
    BACKUP_RETENTION_DAYS           # Retention period in days
EOF
}

# Function to check prerequisites
check_prerequisites() {
    log_info "Checking prerequisites..."

    # Check if backup directory exists
    if [[ ! -d "$BACKUP_DIR" ]]; then
        log_warning "Backup directory doesn't exist, creating: $BACKUP_DIR"
        mkdir -p "$BACKUP_DIR"
    fi

    # Check PostgreSQL connection
    if ! pg_isready -h "$POSTGRES_HOST" -p "$POSTGRES_PORT" -U "$POSTGRES_USER" >/dev/null 2>&1; then
        log_error "Cannot connect to PostgreSQL at $POSTGRES_HOST:$POSTGRES_PORT"
        return 1
    fi

    # Check required tools
    local tools=("pg_dump" "pg_dumpall" "psql" "gzip")
    for tool in "${tools[@]}"; do
        if ! command -v "$tool" >/dev/null 2>&1; then
            log_error "Required tool not found: $tool"
            return 1
        fi
    done

    log_success "All prerequisites met"
    return 0
}

# Function to get database list
get_database_list() {
    psql -h "$POSTGRES_HOST" -p "$POSTGRES_PORT" -U "$POSTGRES_USER" -t -c \
        "SELECT datname FROM pg_database WHERE datistemplate = false AND datname != 'postgres';" 2>/dev/null | \
        sed 's/^[ \t]*//;s/[ \t]*$//' | grep -v '^$' || true
}

# Function to backup globals (roles, tablespaces, etc.)
backup_globals() {
    local backup_file="$BACKUP_DIR/globals_${TIMESTAMP}.sql"
    local compressed_file="$backup_file.gz"

    log_info "Starting globals backup..."

    if pg_dumpall -h "$POSTGRES_HOST" -p "$POSTGRES_PORT" -U "$POSTGRES_USER" -g > "$backup_file" 2>>"$LOG_FILE"; then
        if [[ "$COMPRESS" == "true" ]]; then
            gzip "$backup_file"
            backup_file="$compressed_file"
        fi

        local size=$(du -h "$backup_file" | cut -f1)
        log_success "Globals backup completed: $backup_file ($size)"
        return 0
    else
        log_error "Globals backup failed"
        [[ -f "$backup_file" ]] && rm -f "$backup_file"
        return 1
    fi
}

# Function to backup single database
backup_database() {
    local db_name="$1"
    local backup_type="$2"
    local backup_file="$BACKUP_DIR/${db_name}_${backup_type}_${TIMESTAMP}.sql"
    local compressed_file="$backup_file.gz"

    log_info "Starting backup of database '$db_name' (type: $backup_type)..."

    # Prepare pg_dump options based on backup type
    local pg_dump_opts="-h $POSTGRES_HOST -p $POSTGRES_PORT -U $POSTGRES_USER"

    case "$backup_type" in
        "schema")
            pg_dump_opts="$pg_dump_opts --schema-only"
            ;;
        "data")
            pg_dump_opts="$pg_dump_opts --data-only"
            ;;
        "custom")
            backup_file="$BACKUP_DIR/${db_name}_${backup_type}_${TIMESTAMP}.backup"
            pg_dump_opts="$pg_dump_opts --format=custom"
            ;;
        "full"|*)
            # Default is full backup, no additional options needed
            ;;
    esac

    # Add verbose option if requested
    if [[ "$VERBOSE" == "true" ]]; then
        pg_dump_opts="$pg_dump_opts --verbose"
    fi

    # Perform backup
    if [[ "$backup_type" == "custom" ]]; then
        if pg_dump $pg_dump_opts -d "$db_name" -f "$backup_file" 2>>"$LOG_FILE"; then
            local size=$(du -h "$backup_file" | cut -f1)
            log_success "Database '$db_name' backup completed: $backup_file ($size)"
            return 0
        fi
    else
        if pg_dump $pg_dump_opts -d "$db_name" > "$backup_file" 2>>"$LOG_FILE"; then
            if [[ "$COMPRESS" == "true" ]]; then
                gzip "$backup_file"
                backup_file="$compressed_file"
            fi

            local size=$(du -h "$backup_file" | cut -f1)
            log_success "Database '$db_name' backup completed: $backup_file ($size)"
            return 0
        fi
    fi

    log_error "Database '$db_name' backup failed"
    [[ -f "$backup_file" ]] && rm -f "$backup_file"
    return 1
}

# Function to backup all databases
backup_all_databases() {
    local backup_type="$1"
    local success_count=0
    local total_count=0

    log_info "Starting backup of all databases (type: $backup_type)..."

    # Get list of databases
    local databases
    databases=$(get_database_list)

    if [[ -z "$databases" ]]; then
        log_warning "No user databases found to backup"
        return 0
    fi

    # Count databases
    total_count=$(echo "$databases" | wc -l)
    log_info "Found $total_count database(s) to backup"

    # Backup each database
    while IFS= read -r db_name; do
        [[ -n "$db_name" ]] || continue

        if backup_database "$db_name" "$backup_type"; then
            ((success_count++))
        fi
    done <<< "$databases"

    log_info "Backup summary: $success_count/$total_count databases completed successfully"

    if [[ $success_count -eq $total_count ]]; then
        return 0
    else
        return 1
    fi
}

# Function to clean old backups
cleanup_old_backups() {
    log_info "Cleaning up backups older than $BACKUP_RETENTION_DAYS days..."

    local deleted_count=0

    # Find and delete old backup files
    while IFS= read -r -d '' file; do
        log_info "Removing old backup: $(basename "$file")"
        rm -f "$file"
        ((deleted_count++))
    done < <(find "$BACKUP_DIR" -name "*.sql" -o -name "*.sql.gz" -o -name "*.backup" -type f -mtime "+$BACKUP_RETENTION_DAYS" -print0 2>/dev/null)

    # Also clean old log files
    while IFS= read -r -d '' file; do
        log_info "Removing old log: $(basename "$file")"
        rm -f "$file"
        ((deleted_count++))
    done < <(find "$BACKUP_DIR" -name "backup_*.log" -type f -mtime "+$BACKUP_RETENTION_DAYS" -print0 2>/dev/null)

    if [[ $deleted_count -gt 0 ]]; then
        log_success "Cleaned up $deleted_count old files"
    else
        log_info "No old files to clean up"
    fi
}

# Function to show backup summary
show_summary() {
    log_info "Backup Summary:"
    log_info "==============="
    log_info "Timestamp: $TIMESTAMP"
    log_info "Backup Directory: $BACKUP_DIR"
    log_info "PostgreSQL Host: $POSTGRES_HOST:$POSTGRES_PORT"
    log_info "User: $POSTGRES_USER"
    log_info "Retention: $BACKUP_RETENTION_DAYS days"
    log_info "Compression: $COMPRESS"

    # Show disk usage
    if command -v df >/dev/null 2>&1; then
        local disk_usage
        disk_usage=$(df -h "$BACKUP_DIR" | tail -1)
        log_info "Disk Usage: $disk_usage"
    fi

    # Show recent backups
    log_info "Recent backups:"
    find "$BACKUP_DIR" -maxdepth 1 \( -name "*.sql" -o -name "*.sql.gz" -o -name "*.backup" \) -type f -mtime -1 -ls 2>/dev/null | \
        awk '{print "  " $11 " (" $7 " bytes)"}' | sort || true
}

# Main function
main() {
    # Default values
    DATABASE_NAME="all"
    BACKUP_TYPE="full"
    COMPRESS="false"
    VERBOSE="false"

    # Parse command line arguments
    while [[ $# -gt 0 ]]; do
        case $1 in
            -h|--help)
                show_usage
                exit 0
                ;;
            -v|--verbose)
                VERBOSE="true"
                shift
                ;;
            -c|--compress)
                COMPRESS="true"
                shift
                ;;
            -r|--retention)
                BACKUP_RETENTION_DAYS="$2"
                shift 2
                ;;
            --host)
                POSTGRES_HOST="$2"
                shift 2
                ;;
            --port)
                POSTGRES_PORT="$2"
                shift 2
                ;;
            --user)
                POSTGRES_USER="$2"
                shift 2
                ;;
            -*)
                log_error "Unknown option: $1"
                show_usage
                exit 1
                ;;
            *)
                if [[ -z "${DATABASE_NAME_SET:-}" ]]; then
                    DATABASE_NAME="$1"
                    DATABASE_NAME_SET="true"
                elif [[ -z "${BACKUP_TYPE_SET:-}" ]]; then
                    BACKUP_TYPE="$1"
                    BACKUP_TYPE_SET="true"
                else
                    log_error "Too many arguments"
                    show_usage
                    exit 1
                fi
                shift
                ;;
        esac
    done

    # Validate backup type
    case "$BACKUP_TYPE" in
        "full"|"schema"|"data"|"custom"|"globals")
            ;;
        *)
            log_error "Invalid backup type: $BACKUP_TYPE"
            show_usage
            exit 1
            ;;
    esac

    # Check if password is set
    if [[ -z "${POSTGRES_PASSWORD:-}" ]]; then
        log_error "POSTGRES_PASSWORD environment variable is required"
        exit 1
    fi

    # Export password for PostgreSQL tools
    export PGPASSWORD="$POSTGRES_PASSWORD"

    # Start backup process
    log_info "Starting PostgreSQL backup process..."
    log_info "Target: $DATABASE_NAME"
    log_info "Type: $BACKUP_TYPE"

    # Check prerequisites
    if ! check_prerequisites; then
        log_error "Prerequisites check failed"
        exit 1
    fi

    # Perform backup
    local backup_success="true"

    case "$BACKUP_TYPE" in
        "globals")
            if ! backup_globals; then
                backup_success="false"
            fi
            ;;
        *)
            if [[ "$DATABASE_NAME" == "all" ]]; then
                # Always backup globals when doing full backup
                if ! backup_globals; then
                    log_warning "Globals backup failed, continuing with databases..."
                fi

                if ! backup_all_databases "$BACKUP_TYPE"; then
                    backup_success="false"
                fi
            else
                if ! backup_database "$DATABASE_NAME" "$BACKUP_TYPE"; then
                    backup_success="false"
                fi
            fi
            ;;
    esac

    # Clean up old backups
    cleanup_old_backups

    # Show summary
    show_summary

    # Final status
    if [[ "$backup_success" == "true" ]]; then
        log_success "Backup process completed successfully"
        exit 0
    else
        log_error "Backup process completed with errors"
        exit 1
    fi
}

# Trap signals for cleanup
trap 'log_error "Backup interrupted"; exit 130' INT TERM

# Run main function
main "$@"

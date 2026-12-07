#!/usr/bin/env bash
# Post-failover PostgreSQL recovery coordinator for the Witness node.
# Run as root on CT114. Dry-run is the default; use --execute to rebuild a node.
set -Eeuo pipefail

SSH_USER="root"
REPMGR_CONF="/etc/repmgr.conf"
DB_USER="postgres"
REPMGR_DB="repmgr"
LOG_FILE="/var/log/post-failover-recovery.log"
LOCK_FILE="/run/post-failover-recovery.lock"

# Existing cluster addresses and node names
NODES=("db-standby:192.168.56.103" "db-primary:192.168.56.104")
EXECUTE=0

usage() {
  echo "Usage: $0 [--dry-run|--execute]"
  echo "  --dry-run  Inspect roles and print the recovery plan (default)."
  echo "  --execute  Rebuild the non-primary node as a standby of the current primary."
}

log() {
  local msg="$(date '+%F %T') | $*"
  echo "$msg" | tee -a "$LOG_FILE"
}

die() { log "ERROR: $*"; exit 1; }

for arg in "$@"; do
  case "$arg" in
    --dry-run) EXECUTE=0 ;;
    --execute) EXECUTE=1 ;;
    -h|--help) usage; exit 0 ;;
    *) usage; exit 2 ;;
  esac
done

[[ $EUID -eq 0 ]] || die "Run this script as root on the Witness (CT114)."
command -v ssh >/dev/null 2>&1 || die "ssh client is not installed."
command -v flock >/dev/null 2>&1 || die "flock is not installed."

exec 9>"$LOCK_FILE"
flock -n 9 || die "Another recovery check is already running."

# Store node name/IP in associative arrays.
declare -A IP
for item in "${NODES[@]}"; do
  name="${item%%:*}"
  addr="${item#*:}"
  IP["$name"]="$addr"
done

remote() {
  local node="$1"; shift
  ssh -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new \
    "${SSH_USER}@${IP[$node]}" "$@"
}

# Ask PostgreSQL directly on each node. Returns t for primary, f for standby.
role_recovery() {
  local node="$1"
  remote "$node" "runuser -u postgres -- psql -X -Atqc 'SELECT pg_is_in_recovery()' postgres" 2>/dev/null \
    | tr -d '[:space:]'
}

receiver_host() {
  local node="$1"
  remote "$node" "runuser -u postgres -- psql -X -Atqc \"SELECT COALESCE((SELECT sender_host FROM pg_stat_wal_receiver LIMIT 1), '')\" postgres" 2>/dev/null \
    | tr -d '[:space:]'
}

node_id_for() {
  local primary="$1" target="$2"
  remote "$primary" "runuser -u postgres -- psql -X -Atqc \"SELECT node_id FROM repmgr.nodes WHERE node_name = '${target}'\" ${REPMGR_DB}" 2>/dev/null \
    | tr -d '[:space:]'
}

log "Starting post-failover recovery inspection on $(hostname)."
if (( EXECUTE )); then
  log "MODE: EXECUTE. Recovery may replace the target node's PostgreSQL data directory."
else
  log "MODE: DRY-RUN. No database changes will be made."
fi

# Determine which DB nodes are reachable and query their real PostgreSQL role.
declare -A ROLE
for node in db-standby db-primary; do
  if ! ssh -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new \
      "${SSH_USER}@${IP[$node]}" 'true' >/dev/null 2>&1; then
    ROLE[$node]="unreachable"
    log "$node (${IP[$node]}) is not reachable over SSH."
    continue
  fi
  value="$(role_recovery "$node" || true)"
  case "$value" in
    f) ROLE[$node]="primary" ;;
    t) ROLE[$node]="standby" ;;
    *)
      if remote "$node" "systemctl is-active --quiet postgresql" >/dev/null 2>&1; then
        ROLE[$node]="unknown"
      else
        ROLE[$node]="stopped"
      fi
      ;;
  esac
  log "$node (${IP[$node]}): PostgreSQL role = ${ROLE[$node]}"
done

primaries=()
for node in db-standby db-primary; do
  [[ "${ROLE[$node]}" == "primary" ]] && primaries+=("$node")
done

(( ${#primaries[@]} == 1 )) || die "Expected exactly one reachable PostgreSQL primary; found ${#primaries[@]}. Refusing recovery to avoid split-brain or data loss."
PRIMARY="${primaries[0]}"
if [[ "$PRIMARY" == "db-standby" ]]; then TARGET="db-primary"; else TARGET="db-standby"; fi

[[ "${ROLE[$TARGET]}" != "unreachable" ]] || die "The non-primary node ($TARGET) is not reachable. Nothing to recover yet."
[[ "${ROLE[$TARGET]}" != "unknown" ]] || die "Cannot determine PostgreSQL role on $TARGET. Refusing to continue."
[[ "${ROLE[$TARGET]}" != "primary" ]] || die "$TARGET also reports primary. Possible split-brain. Manual investigation required."

PRIMARY_IP="${IP[$PRIMARY]}"
TARGET_IP="${IP[$TARGET]}"

# If the target is already streaming from the current primary, recovery is complete.
if [[ "${ROLE[$TARGET]}" == "standby" ]]; then
  sender="$(receiver_host "$TARGET" || true)"
  if [[ "$sender" == "$PRIMARY_IP" ]]; then
    log "$TARGET is already a standby streaming from current primary $PRIMARY ($PRIMARY_IP). No recovery needed."
    exit 0
  fi
  log "$TARGET is in standby mode but is not receiving WAL from $PRIMARY_IP. It needs re-cloning/re-registration."
fi

# Resolve the current primary's repmgr node ID for registration.
UPSTREAM_ID="$(node_id_for "$PRIMARY" "$PRIMARY" || true)"
[[ "$UPSTREAM_ID" =~ ^[0-9]+$ ]] || die "Could not resolve repmgr node ID for current primary $PRIMARY. Check repmgr.nodes and /etc/repmgr.conf."

log "Recovery plan: keep $PRIMARY ($PRIMARY_IP) as PRIMARY; rebuild $TARGET ($TARGET_IP) as its STANDBY."
log "Current primary repmgr node ID: $UPSTREAM_ID"

if (( ! EXECUTE )); then
  log "DRY-RUN complete. Review the plan, then run: $0 --execute"
  exit 0
fi

# Require the target's postgres .pgpass because repmgr clone connects to the primary.
remote "$TARGET" "test -r /var/lib/postgresql/.pgpass" || die "Missing /var/lib/postgresql/.pgpass on $TARGET. Configure it before executing recovery."

# Stop PostgreSQL before backing up its old data directory.
log "Stopping PostgreSQL on $TARGET."
remote "$TARGET" "systemctl stop postgresql"

# Determine PGDATA from the node's repmgr configuration and create a compressed safety backup.
PGDATA="$(remote "$TARGET" "awk -F\"'\" '/^[[:space:]]*data_directory[[:space:]]*=/{print \$2; exit}' ${REPMGR_CONF}" 2>/dev/null | tr -d '\r')"
if [[ -z "$PGDATA" ]]; then
  PGDATA="/var/lib/postgresql/15/main"
fi
STAMP="$(date '+%Y%m%d-%H%M%S')"
BACKUP="/var/backups/${TARGET}-pre-recovery-${STAMP}.tar.gz"
log "Creating safety backup of $TARGET data directory ($PGDATA) at $BACKUP."
remote "$TARGET" "mkdir -p /var/backups && test -d '$PGDATA' && tar -czf '$BACKUP' -C \"$(dirname "$PGDATA")\" \"$(basename "$PGDATA")\""

# Preserve the old data directory and prepare a clean clone destination.
OLD_PGDATA="${PGDATA}.pre-recovery-${STAMP}"
log "Moving old data directory to $OLD_PGDATA."
remote "$TARGET" "mv '$PGDATA' '$OLD_PGDATA' && install -d -o postgres -g postgres -m 700 '$PGDATA'"

# Clone from the dynamically discovered current primary.
log "Cloning current primary $PRIMARY ($PRIMARY_IP) onto $TARGET."
remote "$TARGET" "runuser -u postgres -- repmgr -f '$REPMGR_CONF' standby clone -d 'host=$PRIMARY_IP user=repmgr dbname=$REPMGR_DB connect_timeout=2'"

log "Starting PostgreSQL on $TARGET."
remote "$TARGET" "systemctl start postgresql"

# Register the recovered standby against the actual current primary node ID.
log "Registering $TARGET as standby of $PRIMARY (upstream node ID $UPSTREAM_ID)."
remote "$TARGET" "runuser -u postgres -- repmgr -f '$REPMGR_CONF' standby register --force --upstream-node-id='$UPSTREAM_ID'"

# Verify recovery and WAL receiver.
final_role="$(role_recovery "$TARGET" || true)"
[[ "$final_role" == "t" ]] || die "Post-recovery check failed: $TARGET is not confirmed as a standby. Backup remains at $BACKUP."
final_sender="$(receiver_host "$TARGET" || true)"
[[ "$final_sender" == "$PRIMARY_IP" ]] || die "Post-recovery check failed: WAL receiver is not connected to $PRIMARY_IP. Backup remains at $BACKUP."

log "SUCCESS: $TARGET is now a standby streaming from $PRIMARY. Safety backup: $BACKUP"
log "Run 'repmgr -f $REPMGR_CONF cluster show' on a database node to inspect the final cluster."

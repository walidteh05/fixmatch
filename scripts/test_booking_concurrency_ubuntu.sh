#!/usr/bin/env bash
# Ubuntu-native runner for the four Booking concurrency races.
# This script never starts a stack or applies migrations. It requires an already
# approved, identity-verified Disposable stack and explicit fixture-write consent.
set -Eeuo pipefail
IFS=$'\n\t'

usage() {
  cat <<'USAGE'
Usage: test_booking_concurrency_ubuntu.sh \
  --workdir LINUX_PROJECT_ROOT --stack STACK_NAME --supabase-home LINUX_STATE_DIR \
  --project-id PROJECT_ID --stack-id FULL_STACK_ID \
  --compose-project EXACT_LABEL --compose-service database \
  --container-id FULL_CONTAINER_ID --volume EXACT_VOLUME_NAME \
  --mount-destination EXACT_DESTINATION --system-identifier SYSTEM_ID \
  --cli-db-port PORT --published-db-port PORT --confirm-fixture-write

Run only after a separate approval to create and clean the Booking concurrency
fixtures. All identity values must be copied from the approved runtime's actual
CLI/Docker inspection. The CLI endpoint port and Docker published port are
checked independently and are not assumed to be equal.
USAGE
}

fail() { printf 'BLOCKED/FAIL: %s\n' "$*" >&2; exit 1; }
need_value() { [[ -n ${2:-} ]] || fail "Missing value for $1"; }

WORKDIR=''; STACK=''; SUPABASE_HOME_ARG=''; PROJECT_ID=''; STACK_ID=''
COMPOSE_PROJECT=''; COMPOSE_SERVICE=''; CONTAINER_ID=''; VOLUME_NAME=''
MOUNT_DESTINATION=''; SYSTEM_IDENTIFIER=''; CLI_DB_PORT=''; PUBLISHED_DB_PORT=''
CONFIRM_FIXTURE_WRITE=0
while (($#)); do
  case "$1" in
    --workdir) need_value "$1" "${2:-}"; WORKDIR=$2; shift 2 ;;
    --stack) need_value "$1" "${2:-}"; STACK=$2; shift 2 ;;
    --supabase-home) need_value "$1" "${2:-}"; SUPABASE_HOME_ARG=$2; shift 2 ;;
    --project-id) need_value "$1" "${2:-}"; PROJECT_ID=$2; shift 2 ;;
    --stack-id) need_value "$1" "${2:-}"; STACK_ID=$2; shift 2 ;;
    --compose-project) need_value "$1" "${2:-}"; COMPOSE_PROJECT=$2; shift 2 ;;
    --compose-service) need_value "$1" "${2:-}"; COMPOSE_SERVICE=$2; shift 2 ;;
    --container-id) need_value "$1" "${2:-}"; CONTAINER_ID=$2; shift 2 ;;
    --volume) need_value "$1" "${2:-}"; VOLUME_NAME=$2; shift 2 ;;
    --mount-destination) need_value "$1" "${2:-}"; MOUNT_DESTINATION=$2; shift 2 ;;
    --system-identifier) need_value "$1" "${2:-}"; SYSTEM_IDENTIFIER=$2; shift 2 ;;
    --cli-db-port) need_value "$1" "${2:-}"; CLI_DB_PORT=$2; shift 2 ;;
    --published-db-port) need_value "$1" "${2:-}"; PUBLISHED_DB_PORT=$2; shift 2 ;;
    --confirm-fixture-write) CONFIRM_FIXTURE_WRITE=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) usage >&2; fail "Unknown argument: $1" ;;
  esac
done

for pair in \
  'workdir|WORKDIR' 'stack|STACK' 'supabase-home|SUPABASE_HOME_ARG' \
  'project-id|PROJECT_ID' 'stack-id|STACK_ID' 'compose-project|COMPOSE_PROJECT' \
  'compose-service|COMPOSE_SERVICE' \
  'container-id|CONTAINER_ID' 'volume|VOLUME_NAME' \
  'mount-destination|MOUNT_DESTINATION' 'system-identifier|SYSTEM_IDENTIFIER' \
  'cli-db-port|CLI_DB_PORT' 'published-db-port|PUBLISHED_DB_PORT'; do
  key=${pair%%|*}; var=${pair#*|}; [[ -n ${!var} ]] || fail "Required argument --$key is missing"
done
[[ $CONFIRM_FIXTURE_WRITE -eq 1 ]] || fail 'Pass --confirm-fixture-write only after explicit approval for fixture setup and cleanup.'

[[ $WORKDIR == /* && $SUPABASE_HOME_ARG == /* ]] || fail 'Workdir and SUPABASE_HOME must be absolute Linux paths.'
[[ $WORKDIR != /mnt/* && $SUPABASE_HOME_ARG != /mnt/* ]] || fail 'Workdir and SUPABASE_HOME must reside in the Ubuntu filesystem, not a Windows-mounted path.'
[[ $WORKDIR != "$SUPABASE_HOME_ARG" ]] || fail 'Workdir and SUPABASE_HOME must be separate paths.'
[[ $PROJECT_ID != 'fixmatch-local' ]] || fail 'The protected fixmatch-local project_id is forbidden.'
[[ $CLI_DB_PORT =~ ^[0-9]{1,5}$ && $PUBLISHED_DB_PORT =~ ^[0-9]{1,5}$ ]] || fail 'Database ports must be numeric.'
((CLI_DB_PORT > 0 && CLI_DB_PORT < 65536 && PUBLISHED_DB_PORT > 0 && PUBLISHED_DB_PORT < 65536)) || fail 'Database ports must be in range 1..65535.'
[[ $CLI_DB_PORT != 55422 && $PUBLISHED_DB_PORT != 55422 ]] || fail 'Main Local protected port 55422 is forbidden.'
[[ $STACK_ID =~ ^[0-9a-fA-F]{64}$ ]] || fail 'Stack ID must be the full 64-character hex value.'
[[ $COMPOSE_SERVICE == database ]] || fail 'The primary service label must be exactly database.'
[[ $CONTAINER_ID =~ ^[0-9a-fA-F]{64}$ ]] || fail 'Container ID must be the full 64-character hex value.'
[[ $SYSTEM_IDENTIFIER =~ ^[0-9]+$ ]] || fail 'PostgreSQL system identifier must be numeric.'
[[ $MOUNT_DESTINATION == /* && $MOUNT_DESTINATION != / ]] || fail 'Mount destination must be the inspected absolute container path.'

readonly EXPECTED_DOCKER_HOST='unix:///var/run/docker.sock'
readonly REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
readonly TEST_DIR="$REPO_ROOT/supabase/tests"
readonly REQUIRED_MIGRATIONS=(20261206030000 20261206040000 20261208120000 20261208130000)
readonly FORBIDDEN_PORTS=(55422 56422 61422 58432 58433 50655 63765 50181 63327)
readonly FORBIDDEN_STACK_IDS=(
  f1af606f452d4b5219c96fa89aabb6861ae0b8cefb7b5fe0be65eb233d11d82b
  917d860b2b334e9891ee28cc5be88211730d07954b5c6e86f54b0d44dd10efab
)
readonly FORBIDDEN_CONTAINER_IDS=(be8a170f5b42f2447778b2fb5487f9402c42a3f5c8b5ffe859d71f569cce4654)
readonly FORBIDDEN_STACK_NAMES=(
  fixmatch-local
  fixmatch-backfill-pretarget-7c20c0c4
  fixmatch-test-4c4d6899
  cad-vf-05b219fb
  cad-runtime-a7bb7e5c
)
readonly FORBIDDEN_VOLUMES=(
  supabase_db_fixmatch-local
  supabase-db-074820ee2dbed0adc1483935a73d737c
  supabase-db-57eaf3e67190edffe427ec36badb800e
  supabase-db-afb720e30dd0be73c4d67124911299f4
)

for forbidden in "${FORBIDDEN_PORTS[@]}"; do
  [[ $CLI_DB_PORT != "$forbidden" && $PUBLISHED_DB_PORT != "$forbidden" ]] || fail "Protected port $forbidden is forbidden."
done
for forbidden in "${FORBIDDEN_STACK_IDS[@]}"; do
  [[ ${STACK_ID,,} != "$forbidden" ]] || fail "Historical Stack ID $forbidden is forbidden."
done
for forbidden in "${FORBIDDEN_CONTAINER_IDS[@]}"; do
  [[ ${CONTAINER_ID,,} != "$forbidden" ]] || fail "Historical container ID $forbidden is forbidden."
done
for forbidden in "${FORBIDDEN_STACK_NAMES[@]}"; do
  [[ $STACK != "$forbidden" ]] || fail "Historical/protected stack name $forbidden is forbidden."
done
for forbidden in "${FORBIDDEN_VOLUMES[@]}"; do
  [[ $VOLUME_NAME != "$forbidden" ]] || fail "Known protected volume $forbidden is forbidden."
done

for tool in docker supabase python3 realpath findmnt flock pgrep; do
  command -v "$tool" >/dev/null 2>&1 || fail "Required Ubuntu tool is unavailable: $tool"
done
[[ $(uname -s) == Linux ]] || fail 'This runner must execute inside Linux/Ubuntu WSL.'
grep -qi microsoft /proc/sys/kernel/osrelease || fail 'The current Linux kernel does not identify as WSL.'
[[ $(supabase --version 2>/dev/null) == '3.5.0' ]] || fail 'Supabase CLI must be exactly v3.5.0.'
[[ -z ${DOCKER_CONTEXT:-} ]] || fail 'DOCKER_CONTEXT is set; refusing any externally selected Docker context.'
[[ -z ${DOCKER_HOST:-} || $DOCKER_HOST == "$EXPECTED_DOCKER_HOST" ]] || fail 'DOCKER_HOST points away from the Ubuntu Unix socket.'
export DOCKER_HOST=$EXPECTED_DOCKER_HOST
unset DOCKER_CONTEXT
export SUPABASE_HOME=$SUPABASE_HOME_ARG
export SUPABASE_EXPERIMENTAL_STACK=1
export SUPABASE_TELEMETRY_DISABLED=1
export DO_NOT_TRACK=1

[[ $(docker context show) == default ]] || fail 'Docker context is not default.'
[[ $(docker context inspect default --format '{{ .Endpoints.docker.Host }}') == "$EXPECTED_DOCKER_HOST" ]] || fail 'Default Docker context endpoint is not the Ubuntu Unix socket.'
pgrep -x dockerd >/dev/null || fail 'No local dockerd process is running in this Ubuntu distribution.'
daemon_name=$(docker info --format '{{.Name}}')
local_host=$(hostname)
[[ ${daemon_name,,} == ${local_host,,} ]] || fail "Docker daemon name '$daemon_name' does not match this Ubuntu host '$local_host'."
daemon_os=$(docker info --format '{{.OperatingSystem}}')
grep -qi 'Ubuntu' <<<"$daemon_os" || fail "Docker daemon does not identify as Ubuntu: $daemon_os"
grep -qi 'Docker Desktop' <<<"$daemon_os" && fail 'Docker Desktop daemon is forbidden.'
[[ $(docker info --format '{{.DockerRootDir}}') == /var/lib/docker ]] || fail 'Docker Root Dir differs from the approved Ubuntu-local path.'
mount_info=$(findmnt -n -o TARGET,FSTYPE -T /var/lib/docker) || fail 'Cannot establish Docker Root Dir filesystem.'
[[ $mount_info == '/ ext4' ]] || fail "Docker Root Dir is not on Ubuntu root ext4: $mount_info"

[[ -d $WORKDIR/supabase ]] || fail 'Disposable workdir must contain a supabase/ directory.'
[[ -f $WORKDIR/supabase/config.jsonc ]] || fail 'Disposable workdir must use the reviewed config.jsonc format.'
[[ -d $SUPABASE_HOME_ARG ]] || fail 'Dedicated SUPABASE_HOME must already exist for the approved runtime.'
[[ $(realpath -m "$SUPABASE_HOME_ARG") != "$(realpath -m "$HOME/.supabase")" ]] || fail 'The default Supabase home is forbidden; pass a dedicated state root.'
[[ $(realpath "$WORKDIR") != "$REPO_ROOT" ]] || fail 'The repository itself cannot be the Disposable workdir.'
[[ $(findmnt -n -o TARGET,FSTYPE -T "$WORKDIR") == '/ ext4' ]] || fail 'Workdir is not on Ubuntu root ext4.'
[[ $(findmnt -n -o TARGET,FSTYPE -T "$SUPABASE_HOME_ARG") == '/ ext4' ]] || fail 'SUPABASE_HOME is not on Ubuntu root ext4.'

# Supabase CLI v3.5.0 labels Docker containers with the stack data root and derives
# its shared volume from the canonical stacks state root plus the pinned daemon ID.
[[ -d $SUPABASE_HOME_ARG/stacks ]] || fail 'The dedicated Supabase stacks state root is missing.'
[[ -d $SUPABASE_HOME_ARG/stacks/$STACK_ID/data ]] || fail 'The expected Supabase Stack data root is missing.'
readonly EXPECTED_STATE_ROOT="$(realpath "$SUPABASE_HOME_ARG/stacks")"
readonly EXPECTED_STACK_ROOT="$(realpath "$EXPECTED_STATE_ROOT/$STACK_ID/data")"
readonly DOCKER_DAEMON_ID="$(docker info --format '{{.ID}}')"
[[ -n $DOCKER_DAEMON_ID ]] || fail 'Docker did not report a daemon identity.'
readonly EXPECTED_STATE_DIGEST="$(python3 - "$EXPECTED_STATE_ROOT" "$DOCKER_DAEMON_ID" <<'PY'
import hashlib, sys
print(hashlib.sha256((sys.argv[1] + "\0" + sys.argv[2]).encode()).hexdigest())
PY
)"
readonly EXPECTED_VOLUME_NAME="supabase-db-${EXPECTED_STATE_DIGEST:0:32}"
[[ $VOLUME_NAME == "$EXPECTED_VOLUME_NAME" ]] || fail 'Volume name does not match the CLI v3.5.0 state-root/daemon-derived name.'
expected_compose_project=$(python3 - "$WORKDIR" "$STACK" "$STACK_ID" <<'PY'
import os, re, sys
workdir, stack, stack_id = sys.argv[1:]
base = os.path.basename(os.path.realpath(workdir))
project = base if stack == "default" else f"{base}-{stack}"
segment = re.sub(r"[^a-z0-9_-]+", "-", project.lower())[:40] or "stack"
print(f"supabase-{segment}-{stack_id[:12].lower()}")
PY
)
[[ $COMPOSE_PROJECT == "$expected_compose_project" ]] || fail 'Compose project label does not match the CLI v3.5.0 project/stack naming rule.'

config_file=$WORKDIR/supabase/config.jsonc
python3 - "$config_file" "$PROJECT_ID" "$CLI_DB_PORT" <<'PY'
import json, sys
path, expected_project, expected_port = sys.argv[1], sys.argv[2], int(sys.argv[3])
text = open(path, encoding="utf-8").read()
out=[]; i=0; quoted=False; escaped=False
while i < len(text):
    c=text[i]
    if quoted:
        out.append(c)
        if escaped: escaped=False
        elif c == "\\": escaped=True
        elif c == '"': quoted=False
        i+=1; continue
    if c == '"': quoted=True; out.append(c); i+=1; continue
    if text.startswith("//", i):
        j=text.find("\n", i)
        if j < 0: break
        out.append("\n"); i=j+1; continue
    if text.startswith("/*", i):
        j=text.find("*/", i+2)
        if j < 0: raise SystemExit("unterminated JSONC comment")
        out.append(" "); i=j+2; continue
    if c == ',':
        j=i+1
        while j < len(text) and text[j].isspace(): j+=1
        if j < len(text) and text[j] in '}]': i+=1; continue
    out.append(c); i+=1
cfg=json.loads(''.join(out))
assert cfg.get("project_id") == expected_project, "project_id does not match the explicit Disposable ID"
db=cfg.get("db", {})
assert db.get("port") == expected_port, "db.port does not match the verified CLI endpoint port"
assert not db.get("migrations", {}).get("enabled", True), "automatic project migrations must be disabled in the Disposable config"
assert db.get("migrations", {}).get("schema_paths", []) == [], "declarative schema_paths must be empty"
assert not db.get("seed", {}).get("enabled", True), "seed execution must be disabled"
assert db.get("seed", {}).get("sql_paths", []) == [], "seed sql_paths must be empty"
PY

docker_endpoint=$(docker context inspect default --format '{{ .Endpoints.docker.Host }}')
printf 'PREFLIGHT context=default docker_endpoint=%s root=%s workdir=%s project_id=%s stack=%s cli_db_endpoint=127.0.0.1:%s docker_published=127.0.0.1:%s\n' \
  "$docker_endpoint" /var/lib/docker "$WORKDIR" "$PROJECT_ID" "$STACK" "$CLI_DB_PORT" "$PUBLISHED_DB_PORT"

run_id=$(python3 -c 'import uuid; print(uuid.uuid4().hex)')
log_root=$(mktemp -d "${TMPDIR:-/tmp}/fixmatch-booking-concurrency-${run_id}.XXXXXX")
chmod 700 "$log_root"
lock_path="${SUPABASE_HOME_ARG%/}/.fixmatch-booking-concurrency.lock"
exec 9>"$lock_path"
flock -n 9 || fail 'Another Booking concurrency runner holds the lock for this SUPABASE_HOME.'

setup_succeeded=0
fixtures_owned=0
active_pids=()
active_exit_files=()
on_exit() {
  local rc=$?
  trap - EXIT
  if ((rc != 0)); then
    if ((setup_succeeded == 1)); then
      printf 'Fixtures may remain; no automatic cleanup is attempted. Inspect state before retry. Logs: %s\n' "$log_root" >&2
    fi
    if ((${#active_pids[@]})); then
      printf 'Stopping runner-owned CLI process(es) before exit; cleanup remains disabled.\n' >&2
      stop_children
    fi
  fi
  exit "$rc"
}
stop_children() {
  local pid rc index
  for pid in "${active_pids[@]:-}"; do kill -TERM "$pid" 2>/dev/null || true; done
  sleep 1
  for pid in "${active_pids[@]:-}"; do
    kill -0 "$pid" 2>/dev/null && kill -KILL "$pid" 2>/dev/null || true
  done
  for index in "${!active_pids[@]}"; do
    pid=${active_pids[$index]}
    rc=0; wait "$pid" 2>/dev/null || rc=$?
    [[ -z ${active_exit_files[$index]:-} ]] || printf '%s\n' "$rc" >"${active_exit_files[$index]}"
  done
  active_pids=()
  active_exit_files=()
}
on_signal() { printf 'Interrupted; runner-owned SQL clients are being stopped. Fixtures will not be cleaned automatically.\n' >&2; stop_children; exit 130; }
trap on_exit EXIT
trap on_signal INT TERM

extract_json() {
  python3 - "$1" <<'PY'
import json, sys
s=open(sys.argv[1], encoding="utf-8", errors="replace").read()
try:
    value=json.loads(s)
except Exception:
    start=s.find('{'); end=s.rfind('}')
    if start < 0 or end < start: raise SystemExit("no JSON value in command output")
    try: value=json.loads(s[start:end+1])
    except Exception as exc: raise SystemExit(f"invalid JSON output: {exc}")
json.dump(value, sys.stdout, separators=(",", ":"))
PY
}

capture_status() {
  local out="$log_root/stack-status.json" err="$log_root/stack-status.stderr"
  supabase stack status --workdir "$WORKDIR" --stack "$STACK" --output-format json >"$out" 2>"$err" || fail "Supabase stack status failed; see $err"
  extract_json "$out" >"$log_root/stack-status.parsed.json" || fail 'Stack status returned no parseable JSON.'
  python3 - "$log_root/stack-status.parsed.json" "$WORKDIR" "$STACK" "$STACK_ID" "$CLI_DB_PORT" <<'PY'
import json, os, sys
p, wd, name, sid, port=sys.argv[1], os.path.realpath(sys.argv[2]), sys.argv[3], sys.argv[4], int(sys.argv[5])
d=json.load(open(p, encoding="utf-8"))
i=d.get("identity"); endpoints=d.get("endpoints")
assert isinstance(i,dict), "Stack status identity object is missing or has the wrong type"
assert isinstance(endpoints,dict), "Stack status endpoints object is missing or has the wrong type"
project_root=i.get("project_root")
assert isinstance(project_root,str) and project_root, "Stack project_root is missing or has the wrong type"
assert i.get("name")==name and isinstance(i.get("name"),str), "Stack name mismatch or wrong type"
assert i.get("id")==sid and isinstance(i.get("id"),str), "Stack ID mismatch or wrong type"
assert d.get("readiness")=="ready" and isinstance(d.get("readiness"),str), "Stack owner/readiness is not ready or has the wrong type"
assert d.get("owner")=="reachable" and isinstance(d.get("owner"),str), "Stack owner is not reachable or has the wrong type"
assert os.path.realpath(project_root)==wd, "Stack project root mismatch"
e=endpoints.get("database.sql")
assert isinstance(e,dict), "CLI database endpoint object is missing or has the wrong type"
endpoint_port=e.get("port")
assert e.get("protocol")=="tcp" and isinstance(e.get("protocol"),str), "CLI endpoint protocol mismatch or wrong type"
assert e.get("address") in ("127.0.0.1", "localhost") and isinstance(e.get("address"),str), "CLI endpoint address mismatch or wrong type"
assert type(endpoint_port) is int and endpoint_port==port, "CLI database endpoint port mismatch or wrong type"
PY
}

capture_docker_identity() {
  local -a before_ids=() after_ids=()
  mapfile -t before_ids < <(docker ps -aq --no-trunc)
  ((${#before_ids[@]} == 2)) || fail 'The Docker Engine must contain exactly the PostgreSQL service and one Supabase volume helper.'
  local helper_id=''
  for id in "${before_ids[@]}"; do
    if [[ $id != "$CONTAINER_ID" ]]; then
      [[ -z $helper_id ]] || fail 'More than one container exists besides the identified PostgreSQL service.'
      helper_id=$id
    fi
  done
  [[ -n $helper_id ]] || fail 'The expected Supabase volume helper container is missing.'
  docker inspect "$CONTAINER_ID" >"$log_root/container-inspect.json" 2>"$log_root/container-inspect.stderr" || fail 'Docker inspect of the specified container failed.'
  docker inspect "$helper_id" >"$log_root/helper-inspect.json" 2>"$log_root/helper-inspect.stderr" || fail 'Docker inspect of the Supabase volume helper failed.'
  docker volume inspect "$VOLUME_NAME" >"$log_root/volume-inspect.json" 2>"$log_root/volume-inspect.stderr" || fail 'Docker inspect of the specified volume failed.'
  docker port "$CONTAINER_ID" 5432/tcp >"$log_root/docker-port.txt" 2>"$log_root/docker-port.stderr" || fail 'Docker published-port lookup failed.'
  python3 - "$log_root/container-inspect.json" "$log_root/volume-inspect.json" "$log_root/docker-port.txt" \
    "$log_root/helper-inspect.json" "$CONTAINER_ID" "$helper_id" "$STACK_ID" "$EXPECTED_STACK_ROOT" \
    "$COMPOSE_PROJECT" "$COMPOSE_SERVICE" "$VOLUME_NAME" "$EXPECTED_STATE_DIGEST" "$MOUNT_DESTINATION" "$PUBLISHED_DB_PORT" \
    "$(docker info --format '{{.DockerRootDir}}')" <<'PY'
import json, os, sys
ci, vi, pi, hi, cid, helper_id, stack_id, stack_root, project, service, volume, state_digest, dest, port, root=sys.argv[1:]
port=int(port); root=os.path.realpath(root)
c=json.load(open(ci, encoding="utf-8"))[0]
assert c.get("Id")==cid and c.get("State", {}).get("Running") is True, "container identity/state mismatch"
labels=c.get("Config", {}).get("Labels") or {}
assert labels.get("com.supabase.stack")==stack_id, "PostgreSQL Supabase Stack label mismatch"
assert labels.get("com.supabase.stack-root")==stack_root, "PostgreSQL Supabase stack-root label mismatch"
assert labels.get("com.supabase.service")=="database", "PostgreSQL Supabase service label mismatch"
instance_id=labels.get("com.supabase.instance")
assert isinstance(instance_id, str) and instance_id and "/" not in instance_id and instance_id not in (".", ".."), "PostgreSQL instance label is missing or invalid"
assert labels.get("com.docker.compose.project")==project, "PostgreSQL Compose project label mismatch"
assert labels.get("com.docker.compose.service")==service=="database", "PostgreSQL Compose service label mismatch"
assert not labels.get("com.docker.compose.oneoff"), "PostgreSQL service is unexpectedly marked as a one-off container"
mounts=c.get("Mounts", [])
data_mounts=[m for m in mounts if m.get("Type")=="volume" and m.get("Name")==volume and m.get("Destination")==dest and m.get("RW") is True]
key_mounts=[m for m in mounts if m.get("Type")=="bind" and m.get("Destination")=="/etc/postgresql-custom/pgsodium_root.key" and m.get("RW") is False]
assert len(data_mounts)==1 and len(key_mounts)==1 and len(mounts)==2, "PostgreSQL mounts differ from the exact CLI database data/key mounts"
expected_key=os.path.realpath(os.path.join(stack_root, instance_id, "pgsodium_root.key"))
actual_key=os.path.realpath(key_mounts[0].get("Source", ""))
assert actual_key==expected_key and os.path.commonpath([stack_root, actual_key])==stack_root, "PostgreSQL key bind mount differs from the exact CLI instance key path"
bindings=(c.get("NetworkSettings", {}).get("Ports") or {}).get("5432/tcp") or []
assert len(bindings)==1 and bindings[0].get("HostIp")=="127.0.0.1" and int(bindings[0].get("HostPort", 0))==port, "published PostgreSQL binding mismatch"
helper=json.load(open(hi, encoding="utf-8"))[0]
assert helper.get("Id")==helper_id and helper_id!=cid and helper.get("State", {}).get("Running") is True, "volume helper identity/state mismatch"
helper_labels=helper.get("Config", {}).get("Labels") or {}
assert helper_labels.get("com.supabase.stack-managed")=="true", "volume helper is missing the CLI managed label"
assert helper_labels.get("com.supabase.stack")==stack_id, "volume helper Supabase Stack label mismatch"
assert helper_labels.get("com.supabase.stack-root")==stack_root, "volume helper Supabase stack-root label mismatch"
assert helper_labels.get("com.supabase.stack-helper")=="volume", "container is not the CLI volume helper"
assert "com.supabase.instance" not in helper_labels, "shared volume helper unexpectedly carries an instance label"
assert helper_labels.get("com.docker.compose.project")==project, "volume helper Compose project label mismatch"
assert helper_labels.get("com.docker.compose.service")=="database-helper", "volume helper Compose service label mismatch"
assert not helper_labels.get("com.docker.compose.oneoff"), "volume helper is unexpectedly marked as a one-off container"
helper_mounts=helper.get("Mounts", [])
assert len(helper_mounts)==1 and helper_mounts[0].get("Type")=="volume" and helper_mounts[0].get("Name")==volume and helper_mounts[0].get("Destination")=="/store" and helper_mounts[0].get("RW") is True, "volume helper mounts differ from the exact CLI shared-volume mount"
assert helper.get("Config", {}).get("Image")==c.get("Config", {}).get("Image"), "volume helper image differs from the PostgreSQL artifact image"
helper_bindings=helper.get("NetworkSettings", {}).get("Ports") or {}
assert all(not values for values in helper_bindings.values()), "volume helper unexpectedly publishes a host port"
v=json.load(open(vi, encoding="utf-8"))[0]
assert v.get("Name")==volume and v.get("Driver")=="local", "volume identity/driver mismatch"
volume_labels=v.get("Labels") or {}
assert volume_labels.get("com.supabase.stack-managed")=="true", "volume is missing the CLI managed label"
assert volume_labels.get("com.supabase.stack-state-root")==state_digest, "volume Supabase state-root label mismatch"
mountpoint=os.path.realpath(v.get("Mountpoint", ""))
assert os.path.commonpath([root, mountpoint])==root, "volume mountpoint is outside Docker Root Dir"
docker_port=open(pi, encoding="utf-8").read().strip().splitlines()
assert docker_port==[f"127.0.0.1:{port}"], "docker port output differs from inspect binding"
PY
  if docker ps -aq --format '{{.Names}}' | grep -Fxq supabase_db_fixmatch-local; then
    fail 'Main Local container name is present on this supposedly isolated Ubuntu Engine.'
  fi
  mapfile -t after_ids < <(docker ps -aq --no-trunc)
  ((${#after_ids[@]} == 2)) || fail 'Docker container inventory changed while the identity gate was running.'
  [[ ( ${after_ids[0]} == "$CONTAINER_ID" && ${after_ids[1]} == "$helper_id" ) ||
     ( ${after_ids[1]} == "$CONTAINER_ID" && ${after_ids[0]} == "$helper_id" ) ]] || fail 'Docker container inventory changed while the identity gate was running.'
  if docker volume ls -q | grep -Fxq supabase_db_fixmatch-local; then
    fail 'Main Local volume name is present on this supposedly isolated Ubuntu Engine.'
  fi
}

assert_runtime_identity() {
  capture_status
  capture_docker_identity
  local sql="$log_root/database-identity.sql"
  cat >"$sql" <<'SQL'
SELECT current_database() AS database_name,
       current_setting('transaction_read_only') AS transaction_read_only,
       inet_server_port() AS server_port,
       (pg_catalog.pg_control_system()).system_identifier::text AS system_identifier;
SQL
  run_read_query database-identity "$sql" >"$log_root/database-identity.row.json"
  python3 - "$log_root/database-identity.row.json" "$SYSTEM_IDENTIFIER" <<'PY'
import json, sys
r=json.load(open(sys.argv[1], encoding="utf-8"))
assert r.get("database_name")=="postgres", "unexpected database name"
assert r.get("transaction_read_only") in ("on", True), "identity query was not in a read-only transaction"
assert int(r.get("server_port", 0))==5432, "unexpected PostgreSQL internal port"
assert str(r.get("system_identifier"))==sys.argv[2], "PostgreSQL system identifier mismatch"
PY
}

run_read_query() {
  local name=$1 sql_file=$2 out="$log_root/${1}.stdout" err="$log_root/${1}.stderr"
  supabase db query --workdir "$WORKDIR" --stack "$STACK" --agent no -o json --read-only --file "$sql_file" >"$out" 2>"$err" || fail "Read-only query $name failed; inspect $err"
  extract_json "$out" | python3 -c 'import json,sys; d=json.load(sys.stdin); rows=d if isinstance(d,list) else d.get("rows") if isinstance(d,dict) else None; assert isinstance(rows,list) and len(rows)==1, "query did not return exactly one row"; json.dump(rows[0],sys.stdout,separators=(",",":"))'
}

assert_history() {
  local out="$log_root/migration-list.json" err="$log_root/migration-list.stderr"
  supabase migration list --workdir "$WORKDIR" --stack "$STACK" --output-format json >"$out" 2>"$err" || fail "Migration history check failed; inspect $err"
  extract_json "$out" >"$log_root/migration-list.parsed.json" || fail 'Migration list returned no parseable JSON.'
  python3 - "$log_root/migration-list.parsed.json" "${REQUIRED_MIGRATIONS[@]}" <<'PY'
import json, sys
d=json.load(open(sys.argv[1], encoding="utf-8")); required=sys.argv[2:]
rows=d.get("migrations")
assert isinstance(rows, list), "migration list has no migrations array"
for version in required:
    found=[m for m in rows if isinstance(m,dict) and m.get("local")==version]
    assert len(found)==1 and isinstance(found[0].get("local"),str) and found[0].get("remote")==version and isinstance(found[0].get("remote"),str), f"required migration is missing, unapplied, or has wrong field types: {version}"
PY
}

write_query() { printf '%s\n' "$2" >"$log_root/$1.sql"; }

readonly preflight_sql=$(cat <<'SQL'
SELECT to_regprocedure('public.transition_booking(uuid,text,text)') IS NOT NULL AS has_transition,
       to_regprocedure('public.booking_account_delete_redact()') IS NOT NULL AS has_delete_trigger_function,
       EXISTS (SELECT 1 FROM pg_catalog.pg_trigger t WHERE t.tgname='booking_account_delete_redact' AND t.tgrelid='public.bookings'::regclass AND t.tgenabled='O' AND NOT t.tgisinternal) AS has_delete_trigger,
       (SELECT count(*) FROM auth.users WHERE id BETWEEN '91000000-0000-4000-8000-000000000001'::uuid AND '91000000-0000-4000-8000-000000000004'::uuid OR email LIKE 'booking-concurrency-v2-%@example.invalid') AS auth_collision,
       (SELECT count(*) FROM public.profiles WHERE id BETWEEN '91000000-0000-4000-8000-000000000001'::uuid AND '91000000-0000-4000-8000-000000000004'::uuid) AS profile_collision,
       (SELECT count(*) FROM public.technician_profiles WHERE profile_id BETWEEN '91000000-0000-4000-8000-000000000001'::uuid AND '91000000-0000-4000-8000-000000000004'::uuid) AS technician_collision,
       (SELECT count(*) FROM public.bookings WHERE id BETWEEN '94000000-0000-4000-8000-000000000001'::uuid AND '94000000-0000-4000-8000-000000000004'::uuid) AS booking_collision,
       (SELECT count(*) FROM public.addresses WHERE id BETWEEN '93000000-0000-4000-8000-000000000001'::uuid AND '93000000-0000-4000-8000-000000000003'::uuid) AS address_collision,
       (SELECT count(*) FROM public.service_categories WHERE id='92000000-0000-4000-8000-000000000001'::uuid OR slug='booking-concurrency-v2-fixture') AS category_collision,
       (SELECT count(*) FROM public.technician_service_categories WHERE technician_profile_id='91000000-0000-4000-8000-000000000004'::uuid AND category_id='92000000-0000-4000-8000-000000000001'::uuid) AS category_link_collision;
SQL
)
readonly sessions_sql=$(cat <<'SQL'
SELECT count(*) AS active_race_sessions
FROM pg_catalog.pg_stat_activity
WHERE pid <> pg_catalog.pg_backend_pid()
  AND ((usename=current_user AND datname=current_database() AND backend_type='client backend')
    OR application_name LIKE 'fixmatch-ac-%'
    OR application_name LIKE 'booking-concurrency-v2-accept-delete-%'
    OR application_name LIKE 'booking-concurrency-v2-cancel-delete-%'
    OR application_name LIKE 'fixmatch-duplicate-accept-%'
    OR query LIKE '%94000000-0000-4000-8000-000000000001%'
    OR query LIKE '%94000000-0000-4000-8000-000000000002%'
    OR query LIKE '%94000000-0000-4000-8000-000000000003%'
    OR query LIKE '%94000000-0000-4000-8000-000000000004%');
SQL
)

verify_sql_contract() {
  local cleanup="$TEST_DIR/booking_concurrency_cleanup.sql"
  local setup="$TEST_DIR/booking_concurrency_setup.sql"
  local rows=(
    'booking_concurrency_accept_cancel_a.sql|fixmatch-ac-94000000-0000-4000-8000-000000000001-a-ready-|fixmatch-ac-%|fixmatch-ac-94000000-0000-4000-8000-000000000001-b-%'
    'booking_concurrency_accept_cancel_b.sql|fixmatch-ac-94000000-0000-4000-8000-000000000001-b-|fixmatch-ac-%|fixmatch-ac-94000000-0000-4000-8000-000000000001-a-ready-%'
    'booking_concurrency_accept_delete_a.sql|booking-concurrency-v2-accept-delete-a-ready-|booking-concurrency-v2-accept-delete-%|booking-concurrency-v2-accept-delete-b-%'
    'booking_concurrency_accept_delete_b.sql|booking-concurrency-v2-accept-delete-b-|booking-concurrency-v2-accept-delete-%|booking-concurrency-v2-accept-delete-a-ready-%'
    'booking_concurrency_cancel_delete_a.sql|booking-concurrency-v2-cancel-delete-a-ready-|booking-concurrency-v2-cancel-delete-%|booking-concurrency-v2-cancel-delete-b-%'
    'booking_concurrency_cancel_delete_b.sql|booking-concurrency-v2-cancel-delete-b-|booking-concurrency-v2-cancel-delete-%|booking-concurrency-v2-cancel-delete-a-ready-%'
    'booking_concurrency_duplicate_accept_a.sql|fixmatch-duplicate-accept-a-|fixmatch-duplicate-accept-%|fixmatch-duplicate-accept-b-%'
    'booking_concurrency_duplicate_accept_b.sql|fixmatch-duplicate-accept-b-|fixmatch-duplicate-accept-%|fixmatch-duplicate-accept-a-%'
  )
  [[ -f $setup && -f $cleanup ]] || fail 'Booking concurrency setup/cleanup SQL is missing.'
  grep -Fq 'Concurrency fixture collision; no rows were changed' "$setup" || fail 'Setup SQL collision guard is missing.'
  local row file app pattern peer
  for row in "${rows[@]}"; do
    IFS='|' read -r file app pattern peer <<<"$row"
    [[ -f "$TEST_DIR/$file" ]] || fail "Required race SQL is missing: $file"
    grep -Fq -- "$app" "$TEST_DIR/$file" || fail "Application-name prefix drift in $file"
    grep -Fq -- "$peer" "$TEST_DIR/$file" || fail "Peer-session application-name guard missing in $file"
    grep -Fq -- "$pattern" "$cleanup" || fail "Cleanup application-name guard missing for $file"
    if [[ $file == *_a.sql ]]; then
      grep -Fq "wait_event_type = 'Lock'" "$TEST_DIR/$file" || fail "Lock-wait assertion missing in $file"
      grep -Fq 'pg_catalog.pg_blocking_pids(waiting.pid)' "$TEST_DIR/$file" || fail "Blocking-PID assertion missing in $file"
        grep -Eiq 'RAISE EXCEPTION.*(not observed blocked|not blocked)' "$TEST_DIR/$file" || fail "Session A does not fail when its peer was not observed blocked: $file"
    fi
  done
  python3 - "$cleanup" <<'PY'
import pathlib, re, sys
sql=pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
assert not re.search(r"\b(TRUNCATE|DROP\s+TABLE)\b", sql, re.I), "broad cleanup statement found"
assert not re.search(r"\bEXECUTE\s+format\s*\(", sql, re.I), "dynamic cleanup SQL found"
matches=re.findall(r"\bDELETE\s+FROM\s+([a-z_]+\.[a-z_]+)(.*?);", sql, re.I|re.S)
ids={
 "u1":"91000000-0000-4000-8000-000000000001", "u2":"91000000-0000-4000-8000-000000000002",
 "u3":"91000000-0000-4000-8000-000000000003", "u4":"91000000-0000-4000-8000-000000000004",
 "c":"92000000-0000-4000-8000-000000000001",
 "a1":"93000000-0000-4000-8000-000000000001", "a2":"93000000-0000-4000-8000-000000000002",
 "a3":"93000000-0000-4000-8000-000000000003",
 "b1":"94000000-0000-4000-8000-000000000001", "b2":"94000000-0000-4000-8000-000000000002",
 "b3":"94000000-0000-4000-8000-000000000003", "b4":"94000000-0000-4000-8000-000000000004",
}
emails={
 ids["u1"]:"booking-concurrency-v2-cancel@example.invalid",
 ids["u2"]:"booking-concurrency-v2-delete-accept@example.invalid",
 ids["u3"]:"booking-concurrency-v2-delete-cancel@example.invalid",
 ids["u4"]:"booking-concurrency-v2-technician@example.invalid",
}
def norm(s): return re.sub(r"\s+", " ", s).strip().lower()
def in_list(values): return "where id in ( " + ", ".join("'"+v+"'::uuid" for v in values) + ")"
expected={
 "public.bookings":in_list([ids[k] for k in ("b1","b2","b3","b4")]),
 "public.technician_service_categories":f"where technician_profile_id='{ids['u4']}' and category_id='{ids['c']}'",
 "public.addresses":in_list([ids[k] for k in ("a1","a2","a3")]),
 "auth.users":"where "+" or ".join(f"(id='{uid}' and email='{email}')" for uid,email in emails.items()),
 "public.service_categories":f"where id='{ids['c']}' and slug='booking-concurrency-v2-fixture'",
}
assert len(matches)==len(expected), "cleanup must contain exactly the five reviewed fixture-table DELETE statements"
seen={}
for table, body in matches:
    table=table.lower()
    assert table not in seen, f"duplicate DELETE table: {table}"
    seen[table]=norm(body)
assert seen==expected, "cleanup DELETE predicates differ from the exact reviewed fixture identities"
PY
}

assert_zero_collision() {
  local row=$1
  python3 - "$row" <<'PY'
import json,sys
r=json.loads(sys.argv[1])
truths=("has_transition","has_delete_trigger_function","has_delete_trigger")
assert all(r.get(k) is True for k in truths), "required Booking schema/trigger is missing or disabled"
counts=("auth_collision","profile_collision","technician_collision","booking_collision","address_collision","category_collision","category_link_collision")
assert all(int(r.get(k,-1))==0 for k in counts), "fixture collision found; setup is blocked"
PY
}

assert_fixture_counts() {
  local mode=$1 row=$2
  python3 - "$mode" "$row" <<'PY'
import json,sys
mode,r=sys.argv[1],json.loads(sys.argv[2])
if mode=="before": expected={"users":4,"profiles":4,"technician_profiles":1,"addresses":3,"bookings":4,"categories":1,"category_links":1}
else: expected={k:0 for k in ("users","profiles","technician_profiles","addresses","bookings","categories","category_links")}
assert all(int(r.get(k,-1))==v for k,v in expected.items()), f"fixture counts do not match {mode} expectation"
PY
}

assert_sessions_zero() {
  local row=$1
  python3 - "$row" <<'PY'
import json,sys
r=json.loads(sys.argv[1]); assert int(r.get("active_race_sessions",-1))==0, "active client/test session remains; cleanup is blocked"
PY
}

has_stack_query_process() {
  python3 - "$STACK" <<'PY'
import glob, os, sys
stack=sys.argv[1]
for path in glob.glob('/proc/[0-9]*/cmdline'):
    try:
        raw=open(path, 'rb').read()
        args=[part.decode(errors='replace') for part in raw.split(b'\0') if part]
    except (OSError, PermissionError):
        continue
    if not args or os.path.basename(args[0]) != 'supabase':
        continue
    if len(args) < 3 or args[1:3] != ['db', 'query']:
        continue
    for i, arg in enumerate(args):
        if arg == '--stack' and i+1 < len(args) and args[i+1] == stack:
            print(path.split('/')[2])
            raise SystemExit(0)
        if arg == '--stack='+stack:
            print(path.split('/')[2])
            raise SystemExit(0)
raise SystemExit(4)
PY
}

wait_pair() {
  local race=$1 pid_a=$2 pid_b=$3 out_a=$4 err_a=$5 out_b=$6 err_b=$7
  local deadline=$((SECONDS+130)) timed_out=0 exit_a="${out_a%.stdout}.exitcode" exit_b="${out_b%.stdout}.exitcode"
  active_pids=("$pid_a" "$pid_b")
  active_exit_files=("$exit_a" "$exit_b")
  while kill -0 "$pid_a" 2>/dev/null || kill -0 "$pid_b" 2>/dev/null; do
    if ((SECONDS >= deadline)); then timed_out=1; break; fi
    sleep 0.2
  done
  if ((timed_out)); then
    printf 'Race %s exceeded 130 seconds; terminating only runner-owned CLI processes.\n' "$race" >&2
    stop_children
    local rc_a rc_b
    rc_a=$(cat "$exit_a"); rc_b=$(cat "$exit_b")
    printf 'RACE %s A process/CLI exit=%s stdout=%s stderr=%s; B process/CLI exit=%s stdout=%s stderr=%s\n' \
      "$race" "$rc_a" "$out_a" "$err_a" "$rc_b" "$out_b" "$err_b"
    fail "Race $race timed out; fixtures are preserved."
  fi
  local rc_a=0 rc_b=0
  wait "$pid_a" || rc_a=$?
  wait "$pid_b" || rc_b=$?
  active_pids=()
  active_exit_files=()
  printf '%s\n' "$rc_a" >"$exit_a"
  printf '%s\n' "$rc_b" >"$exit_b"
  printf 'RACE %s A process/CLI exit=%s stdout=%s stderr=%s; B process/CLI exit=%s stdout=%s stderr=%s\n' \
    "$race" "$rc_a" "$out_a" "$err_a" "$rc_b" "$out_b" "$err_b"
  ((rc_a == 0 && rc_b == 0)) || fail "Race $race had a non-zero A/B exit status; fixtures are preserved."
  if has_stack_query_process; then
    fail "A Supabase query process remains after race $race."
  else
    local process_check_rc=$?
    ((process_check_rc == 4)) || fail "Could not verify Supabase query process state after race $race."
  fi
  write_query "active-sessions-after-$race" "$sessions_sql"
  local sessions_row
  sessions_row=$(run_read_query "active-sessions-after-$race" "$log_root/active-sessions-after-$race.sql")
  assert_sessions_zero "$sessions_row" || fail "Race $race left an active database session; no further race or cleanup will run."
}

run_race() {
  local race=$1 a_file=$2 b_file=$3
  local dir="$log_root/$race"
  mkdir -m 700 "$dir"
  local a_out="$dir/a.stdout" a_err="$dir/a.stderr" b_out="$dir/b.stdout" b_err="$dir/b.stderr"
  supabase db query --workdir "$WORKDIR" --stack "$STACK" --agent no -o json --file "$TEST_DIR/$a_file" >"$a_out" 2>"$a_err" &
  local pid_a=$!
  supabase db query --workdir "$WORKDIR" --stack "$STACK" --agent no -o json --file "$TEST_DIR/$b_file" >"$b_out" 2>"$b_err" &
  local pid_b=$!
  wait_pair "$race" "$pid_a" "$pid_b" "$a_out" "$a_err" "$b_out" "$b_err"
  cat "$a_out" "$a_err" "$b_out" "$b_err" >"$dir/combined.log"
  printf 'PASS race=%s (A/B exit zero; Session A SQL lock/blocker assertion completed; raw stdout/stderr retained)\n' "$race"
}

readonly fixture_counts_before_sql=$(cat <<'SQL'
SELECT (SELECT count(*) FROM auth.users WHERE id BETWEEN '91000000-0000-4000-8000-000000000001'::uuid AND '91000000-0000-4000-8000-000000000004'::uuid) AS users,
       (SELECT count(*) FROM public.profiles WHERE id BETWEEN '91000000-0000-4000-8000-000000000001'::uuid AND '91000000-0000-4000-8000-000000000004'::uuid) AS profiles,
       (SELECT count(*) FROM public.technician_profiles WHERE profile_id BETWEEN '91000000-0000-4000-8000-000000000001'::uuid AND '91000000-0000-4000-8000-000000000004'::uuid) AS technician_profiles,
       (SELECT count(*) FROM public.addresses WHERE id BETWEEN '93000000-0000-4000-8000-000000000001'::uuid AND '93000000-0000-4000-8000-000000000003'::uuid) AS addresses,
       (SELECT count(*) FROM public.bookings WHERE id BETWEEN '94000000-0000-4000-8000-000000000001'::uuid AND '94000000-0000-4000-8000-000000000004'::uuid) AS bookings,
       (SELECT count(*) FROM public.service_categories WHERE id='92000000-0000-4000-8000-000000000001'::uuid OR slug='booking-concurrency-v2-fixture') AS categories,
       (SELECT count(*) FROM public.technician_service_categories WHERE technician_profile_id='91000000-0000-4000-8000-000000000004'::uuid AND category_id='92000000-0000-4000-8000-000000000001'::uuid) AS category_links;
SQL
)
readonly fixture_counts_after_sql="$fixture_counts_before_sql"

assert_final_state() {
  local name=$1 sql=$2 expected=$3
  write_query "$name" "$sql"
  local row
  row=$(run_read_query "$name" "$log_root/$name.sql")
  python3 - "$row" "$expected" <<'PY'
import json,sys
r=json.loads(sys.argv[1]); case=sys.argv[2]
if case=="accept-cancel":
    assert r.get("status")=="cancelled" and r.get("cancellation_reason_code")=="other" and r.get("accepted_at_set") is True and r.get("cancelled_at_set") is True
elif case=="accept-delete":
    assert r.get("user_deleted") is True and r.get("status")=="cancelled" and r.get("cancellation_reason_code")=="account_deleted" and r.get("customer_redacted") is True and r.get("pii_redacted") is True
elif case=="cancel-delete":
    assert r.get("user_deleted") is True and r.get("status")=="cancelled" and r.get("cancellation_reason_code")=="other" and r.get("customer_redacted") is True and r.get("pii_redacted") is True
elif case=="duplicate-accept":
    assert r.get("status")=="accepted" and r.get("accepted_at_set") is True
else: raise SystemExit("unknown final-state case")
PY
  printf 'PASS final-state=%s\n' "$name"
}

verify_sql_contract
assert_runtime_identity
assert_history

write_query schema-fixture-preflight "$preflight_sql"
preflight_row=$(run_read_query schema-fixture-preflight "$log_root/schema-fixture-preflight.sql")
assert_zero_collision "$preflight_row" || fail 'Schema, trigger, or fixture-collision gate failed; setup was not attempted.'
write_query active-sessions-before-setup "$sessions_sql"
session_row=$(run_read_query active-sessions-before-setup "$log_root/active-sessions-before-setup.sql")
assert_sessions_zero "$session_row" || fail 'Database client sessions exist before setup; setup is blocked.'

supabase db query --workdir "$WORKDIR" --stack "$STACK" --agent no -o json --file "$TEST_DIR/booking_concurrency_setup.sql" >"$log_root/setup.stdout" 2>"$log_root/setup.stderr" || fail 'Fixture setup failed; no cleanup will be attempted. Inspect fixture state before retry.'
setup_succeeded=1
write_query fixture-counts-before "$fixture_counts_before_sql"
count_row=$(run_read_query fixture-counts-before "$log_root/fixture-counts-before.sql")
assert_fixture_counts before "$count_row" || fail 'Setup returned success but exact fixture counts do not match; fixtures are preserved.'
fixtures_owned=1

run_race accept-cancel booking_concurrency_accept_cancel_a.sql booking_concurrency_accept_cancel_b.sql
assert_final_state accept-cancel-state "SELECT status, cancellation_reason_code, accepted_at IS NOT NULL AS accepted_at_set, cancelled_at IS NOT NULL AS cancelled_at_set FROM public.bookings WHERE id='94000000-0000-4000-8000-000000000001';" accept-cancel
run_race accept-delete booking_concurrency_accept_delete_a.sql booking_concurrency_accept_delete_b.sql
assert_final_state accept-delete-state "SELECT NOT EXISTS(SELECT 1 FROM auth.users WHERE id='91000000-0000-4000-8000-000000000002') AS user_deleted, status, cancellation_reason_code, customer_profile_id IS NULL AS customer_redacted, pii_redacted_at IS NOT NULL AS pii_redacted FROM public.bookings WHERE id='94000000-0000-4000-8000-000000000002';" accept-delete
run_race cancel-delete booking_concurrency_cancel_delete_a.sql booking_concurrency_cancel_delete_b.sql
assert_final_state cancel-delete-state "SELECT NOT EXISTS(SELECT 1 FROM auth.users WHERE id='91000000-0000-4000-8000-000000000003') AS user_deleted, status, cancellation_reason_code, customer_profile_id IS NULL AS customer_redacted, pii_redacted_at IS NOT NULL AS pii_redacted FROM public.bookings WHERE id='94000000-0000-4000-8000-000000000003';" cancel-delete
run_race duplicate-accept booking_concurrency_duplicate_accept_a.sql booking_concurrency_duplicate_accept_b.sql
assert_final_state duplicate-accept-state "SELECT status, accepted_at IS NOT NULL AS accepted_at_set FROM public.bookings WHERE id='94000000-0000-4000-8000-000000000004';" duplicate-accept

assert_runtime_identity
write_query active-sessions-before-cleanup "$sessions_sql"
session_row=$(run_read_query active-sessions-before-cleanup "$log_root/active-sessions-before-cleanup.sql")
assert_sessions_zero "$session_row" || fail 'Active PostgreSQL client/session detected; cleanup is blocked and fixtures remain.'
((fixtures_owned == 1)) || fail 'Runner has no successful setup ownership marker; cleanup is forbidden.'

supabase db query --workdir "$WORKDIR" --stack "$STACK" --agent no -o json --file "$TEST_DIR/booking_concurrency_cleanup.sql" >"$log_root/cleanup.stdout" 2>"$log_root/cleanup.stderr" || fail 'Guarded cleanup failed; do not retry until fixture/session state is inspected.'
write_query fixture-counts-after "$fixture_counts_after_sql"
count_row=$(run_read_query fixture-counts-after "$log_root/fixture-counts-after.sql")
assert_fixture_counts after "$count_row" || fail 'Post-cleanup fixture count is non-zero; do not repeat cleanup.'
write_query active-sessions-after-cleanup "$sessions_sql"
session_row=$(run_read_query active-sessions-after-cleanup "$log_root/active-sessions-after-cleanup.sql")
assert_sessions_zero "$session_row" || fail 'Unexpected Booking database session remains after cleanup.'
assert_runtime_identity
printf 'PASS: all four Booking races, blocking evidence, final states, session gates, and guarded fixture cleanup verified. Logs: %s\n' "$log_root"

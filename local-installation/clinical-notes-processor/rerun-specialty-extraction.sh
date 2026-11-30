#!/usr/bin/env bash
#
# rerun-specialty-extraction.sh — re-run ONLY the specialist-visit extraction
# (specialty_encounters) with another Ollama model, e.g. gemma4:12b, without changing the
# model the application uses for questions. See RERUN_SPECIALTY_MODEL.md.
#
# What it does, in order:
#   1. checks Docker, this folder and Ollama (Gemma 4 needs Ollama 0.30.9 or newer),
#   2. downloads the model if it is not there yet,
#   3. checks that the model fits on the GPU together with the embedding model
#      (16384-token context, 100% on the GPU, at most 14.5 GB in use). If the 8-bit
#      model does not fit, it falls back to the 4-bit model automatically,
#   4. backs up the database (all tables, including the current visit rows),
#   5. pauses the web UI so nobody loads a second model during the run,
#   6. re-extracts the visits of every patient (or only --patient-id ones) with the model,
#   7. restarts the web UI and writes the run statistics.
#
# Steps 5-7 take many hours, so they run in the background: you can close the SSH session.
# The per-variable (yes/no) extraction and the question answering are not touched.
#
# Run it from this folder:
#   ./rerun-specialty-extraction.sh --check          # steps 1-3 only (a few minutes)
#   ./rerun-specialty-extraction.sh                  # everything (gemma4:12b, 8-bit)
#   ./rerun-specialty-extraction.sh --model gemma4:12b-it-q4_K_M
#   ./rerun-specialty-extraction.sh --patient-id Patient_12 --patient-id Patient_47
#
# Options:
#   --model TAG          Ollama tag (default gemma4:12b-it-q8_0, falls back to -q4_K_M)
#   --check              only checks, pull and GPU fit; changes nothing
#   --patient-id ID      only this patient (repeatable); default: all patients
#   --keep-app-running   do not pause the web UI during the run
#   --foreground         run in this terminal instead of in the background
#   --yes                do not ask for confirmation

set -euo pipefail
cd "$(dirname "$0")"

MODEL="gemma4:12b-it-q8_0"
FALLBACK_MODEL="gemma4:12b-it-q4_K_M"
MIN_OLLAMA="0.30.9"
GPU_LIMIT_MIB=14848          # 14.5 GB: model + context + embedding model, with a margin
NUM_CTX=16384                # the application's context window
OLLAMA_URL="${OLLAMA_URL:-http://localhost:11434}"
CHECK_ONLY=0; KEEP_APP=0; FOREGROUND=0; YES=0; PHASE=""
PATIENT_IDS=()

while [ $# -gt 0 ]; do
  case "$1" in
    --model) MODEL="$2"; FALLBACK_MODEL=""; shift 2 ;;
    --check) CHECK_ONLY=1; shift ;;
    --patient-id) PATIENT_IDS+=("$2"); shift 2 ;;
    --keep-app-running) KEEP_APP=1; shift ;;
    --foreground) FOREGROUND=1; shift ;;
    --yes) YES=1; shift ;;
    --_run) PHASE="run"; shift ;;          # internal: the long background part
    -h|--help) sed -n '2,35p' "$0"; exit 0 ;;
    *) echo "ERROR: unknown option $1 (see --help)" >&2; exit 2 ;;
  esac
done

say()  { echo "$(date '+%Y-%m-%d %H:%M:%S') | $*"; }
fail() { echo "ERROR: $*" >&2; exit 1; }

# Patient ids travel to the container (and to the background phase) as JSON.
ids_json() {
  if [ ${#PATIENT_IDS[@]} -eq 0 ]; then echo "null"; return; fi
  local out="[" sep="" id
  for id in "${PATIENT_IDS[@]}"; do out+="${sep}\"${id//\"/}\""; sep=","; done
  echo "${out}]"
}

# --------------------------------------------------------------------------------------
# The long part: runs in the background (or in the foreground with --foreground).
# --------------------------------------------------------------------------------------
run_phase() {
  local log="$1" paused=0 status=0
  restart_app() {
    if [ "$paused" -eq 1 ]; then
      say "Restarting the web UI"
      docker compose start open-webui >/dev/null || say "WARNING: could not restart open-webui; run: docker compose start open-webui"
      paused=0
    fi
  }
  trap restart_app EXIT

  if [ "$KEEP_APP" -eq 0 ]; then
    say "Pausing the web UI for the duration of the run (docker compose stop open-webui)"
    docker compose stop open-webui >/dev/null && paused=1
  fi

  say "Starting the visit extraction with ${MODEL} (patients: $(ids_json))"
  # Shell variables override .env in docker compose, so only this run uses the new model.
  CLINICAL_OLLAMA_MODEL="$MODEL" docker compose run --rm -T --name cnp-specialty-rerun \
    -e RERUN_PATIENT_IDS="$(ids_json)" clinical-api python - <<'PY' || status=$?
import asyncio, json, os, sys

from core.logging import configure_logging, get_logger
from core.settings import get_settings
from variables.defs import load_variables
from variables.specialty_date_extraction import extract_all_specialty_dates
from variables.specialty_dates import init as init_specialty_dates

settings = get_settings()
configure_logging(settings.log_level)
log = get_logger("rerun_specialty_extraction")
init_specialty_dates(settings.db_path)
summary = asyncio.run(
    extract_all_specialty_dates(
        settings.db_path,
        load_variables(settings.variables_path),
        model=settings.ollama_model,
        token_budget=settings.retrieval_token_budget,
        force=True,
        use_prefilter=True,
        patient_ids=json.loads(os.environ.get("RERUN_PATIENT_IDS") or "null"),
    )
)
result = {
    "model": settings.ollama_model,
    "specialty_encounters_extracted": summary.extracted,
    "specialty_encounters_skipped": summary.skipped,
    "specialty_encounters_failed": summary.failed,
}
log.info("extraction complete: %s", result)
if summary.failed:
    log.error("%d patient(s) failed (Ollama call failed); their previous rows were kept. "
              "Rerun this script with --patient-id for those patients.", summary.failed)
sys.exit(1 if summary.failed else 0)
PY

  restart_app
  if [ -f run-statistics.sh ] && [ -f run_statistics.py ]; then
    say "Writing the run statistics"
    CLINICAL_OLLAMA_MODEL="$MODEL" ./run-statistics.sh "$log" >/dev/null 2>&1 \
      && say "Run statistics saved: $(ls -t run-statistics-*.txt | head -1)" \
      || say "WARNING: run statistics failed; run: CLINICAL_OLLAMA_MODEL=$MODEL ./run-statistics.sh $log"
  fi
  if [ "$status" -eq 0 ]; then
    say "DONE: all visits re-extracted with ${MODEL}."
  else
    say "FINISHED WITH ERRORS (exit ${status}): see the FAILED lines above."
  fi
  say "IMPORTANT: .env still says CLINICAL_OLLAMA_MODEL=$(grep -E '^CLINICAL_OLLAMA_MODEL=' .env | cut -d= -f2-)."
  say "A later scripts.extract or preprocess-data.sh would redo these visits with that model."
  say "See RERUN_SPECIALTY_MODEL.md, 'After the run'."
  return "$status"
}

if [ "$PHASE" = "run" ]; then
  run_phase "$RERUN_LOG"
  exit $?
fi

# --------------------------------------------------------------------------------------
# 1. Checks
# --------------------------------------------------------------------------------------
command -v docker >/dev/null 2>&1 || fail "docker is not installed or not on PATH."
command -v curl   >/dev/null 2>&1 || fail "curl is not installed."
command -v ollama >/dev/null 2>&1 || fail "the ollama command is not on PATH (run this on the server where Ollama is installed)."
[ -f docker-compose.yml ] || fail "run this from the clinical-notes-processor folder (no docker-compose.yml here)."
[ -f .env ] || fail "no .env here (see README.md Step 5)."

curl -fsS "$OLLAMA_URL/api/version" >/dev/null 2>&1 || fail "Ollama does not answer at $OLLAMA_URL (sudo systemctl status ollama)."
version="$(curl -fsS "$OLLAMA_URL/api/version" | sed -E 's/.*"version":"([^"]+)".*/\1/')"
if [ "$(printf '%s\n%s\n' "$MIN_OLLAMA" "$version" | sort -V | head -1)" != "$MIN_OLLAMA" ]; then
  cat >&2 <<EOF
ERROR: Ollama $version is too old for Gemma 4 (needs $MIN_OLLAMA or newer). Update it with:

    curl -fsSL https://ollama.com/install.sh | sh
    sudo systemctl daemon-reload && sudo systemctl restart ollama
    curl -s $OLLAMA_URL/api/version

Your settings in 'sudo systemctl edit ollama' (OLLAMA_HOST, OLLAMA_NUM_PARALLEL) are kept.
Your downloaded models are kept. Full steps: RERUN_SPECIALTY_MODEL.md, "Upgrading Ollama".
Then run this script again.
EOF
  exit 1
fi
say "Ollama $version: OK"

if command -v nvidia-smi >/dev/null 2>&1; then HAVE_GPU=1; else HAVE_GPU=0; say "WARNING: nvidia-smi not found; the GPU memory check is skipped."; fi
EMBED_MODEL="$(grep -E '^CLINICAL_EMBEDDING_MODEL=' .env | cut -d= -f2- || true)"
EMBED_MODEL="${EMBED_MODEL:-nomic-embed-text}"

unload_all() {
  local m
  for m in $(ollama ps 2>/dev/null | awk 'NR>1 {print $1}'); do ollama stop "$m" >/dev/null 2>&1 || true; done
  sleep 3
}

# --------------------------------------------------------------------------------------
# 2-3. Pull and GPU fit
# --------------------------------------------------------------------------------------
fits_gpu() {   # $1 = model tag; prints the measurement, returns 0 when it fits
  local m="$1" used proc
  if ! ollama show "$m" >/dev/null 2>&1; then
    say "Downloading $m (about 8-13 GB; this can take a while)"
    ollama pull "$m" || fail "could not download $m"
  fi
  say "Checking that $m fits on the GPU with $EMBED_MODEL and a ${NUM_CTX}-token context"
  unload_all
  curl -fsS "$OLLAMA_URL/api/embed" -d "{\"model\":\"$EMBED_MODEL\",\"input\":\"test\",\"keep_alive\":\"5m\"}" >/dev/null \
    || fail "the embedding model $EMBED_MODEL does not load"
  curl -fsS "$OLLAMA_URL/api/generate" \
    -d "{\"model\":\"$m\",\"prompt\":\"Reply OK.\",\"stream\":false,\"keep_alive\":\"5m\",\"options\":{\"num_ctx\":$NUM_CTX,\"num_predict\":2,\"temperature\":0}}" >/dev/null \
    || fail "$m does not load in Ollama"
  proc="$(ollama ps | awk -v m="$m" '$1==m {for(i=1;i<=NF;i++) if ($i ~ /GPU|CPU/) {print $(i-1)" "$i; exit}}')"
  if [ "$HAVE_GPU" -eq 1 ]; then
    used="$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | head -1 | tr -d ' ')"
  else
    used=0
  fi
  say "  $m: ${proc:-unknown}, GPU memory in use ${used} MiB (limit ${GPU_LIMIT_MIB} MiB)"
  unload_all
  [[ "$proc" == "100% GPU" ]] && [ "$used" -le "$GPU_LIMIT_MIB" ]
}

if ! fits_gpu "$MODEL"; then
  if [ -n "$FALLBACK_MODEL" ]; then
    say "$MODEL does not fit with enough margin; trying $FALLBACK_MODEL"
    MODEL="$FALLBACK_MODEL"
    fits_gpu "$MODEL" || fail "$MODEL does not fit either. Is something else using the GPU? (nvidia-smi)"
  else
    fail "$MODEL does not fit on the GPU with enough margin."
  fi
fi
say "GPU check: $MODEL fits"

if [ "$CHECK_ONLY" -eq 1 ]; then
  say "Check finished; nothing was changed. Run without --check to start the re-extraction with $MODEL."
  exit 0
fi

# --------------------------------------------------------------------------------------
# 4. Confirmation and backup
# --------------------------------------------------------------------------------------
current="$(grep -E '^CLINICAL_OLLAMA_MODEL=' .env | cut -d= -f2- || true)"
cat <<EOF

About to re-extract the specialist visits with: $MODEL
  Patients:          $( [ ${#PATIENT_IDS[@]} -eq 0 ] && echo "all" || echo "${PATIENT_IDS[*]}")
  Replaces:          the current visit rows of those patients (a backup is made first)
  Not changed:       the yes/no variables, the question answering (stays on ${current:-qwen3:8b})
  Web UI:            $( [ "$KEEP_APP" -eq 1 ] && echo "stays running" || echo "paused during the run, restarted afterwards")
  Expected duration: roughly 15-25 hours for all 51 patients (13 h with qwen3:8b)

EOF
if [ "$YES" -eq 0 ]; then
  read -r -p "Continue? [y/N] " answer
  [[ "$answer" =~ ^[Yy] ]] || { echo "Stopped; nothing was changed."; exit 0; }
fi

stamp="$(date +%Y%m%d-%H%M%S)"
backup="/data/registry/registry-backup-before-specialty-rerun-${stamp}.db"
say "Backing up the database to $backup (inside the registry-data volume)"
docker compose run --rm -T -e BACKUP_PATH="$backup" clinical-api python - <<'PY' || fail "backup failed; nothing was changed"
import os, sqlite3
from core.settings import get_settings
src = sqlite3.connect(get_settings().db_path)
dst = sqlite3.connect(os.environ["BACKUP_PATH"])
src.backup(dst)
rows = dst.execute("SELECT COUNT(*) FROM specialty_encounters").fetchone()[0]
dst.close(); src.close()
print(f"backup written: {rows} visit rows")
PY
echo "$backup" > .last-specialty-rerun-backup

# --------------------------------------------------------------------------------------
# 5-7. The long part
# --------------------------------------------------------------------------------------
export RERUN_LOG="extraction-${MODEL//[:\/]/_}-${stamp}.log"
args=(--_run --model "$MODEL")
[ "$KEEP_APP" -eq 1 ] && args+=(--keep-app-running)
for id in ${PATIENT_IDS[@]+"${PATIENT_IDS[@]}"}; do args+=(--patient-id "$id"); done

if [ "$FOREGROUND" -eq 1 ]; then
  "$0" "${args[@]}" 2>&1 | tee "$RERUN_LOG"
  exit "${PIPESTATUS[0]}"
fi

nohup setsid "$0" "${args[@]}" > "$RERUN_LOG" 2>&1 < /dev/null &
cat <<EOF

The re-extraction is running in the background (process $!). You can close this session.

  Follow it:       tail -f $RERUN_LOG
  Progress:        grep -c ': complete (' $RERUN_LOG     (patients done)
  Stop it:         docker stop cnp-specialty-rerun
                   (finished patients keep their new rows, the others keep their old rows)
  Backup:          $backup
EOF

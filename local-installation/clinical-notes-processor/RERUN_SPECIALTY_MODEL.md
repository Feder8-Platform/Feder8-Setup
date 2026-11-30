# Re-running the visit extraction with another model (e.g. Gemma 4 12B)

`rerun-specialty-extraction.sh` re-runs **only** the specialist-visit extraction
(`specialty_encounters`) with another Ollama model.
- **Not touched:** the yes/no variables (`patient_variables`) and the question answering
  in the web UI. Both keep using the model in `.env` (`qwen3:8b`).
- **Model:** the default is `gemma4:12b` in 8-bit (`gemma4:12b-it-q8_0`). If that does
  not fit on the GPU with enough margin, the script uses the 4-bit version
  (`gemma4:12b-it-q4_K_M`) instead.

**Why Gemma 4 12B.** In a comparison on synthetic notes (20 records, 435 visits),
gemma4:12b was the most accurate local model:

| Model | Recall | Precision | F1 |
|---|---|---|---|
| gemma4:12b 8-bit | 0.899 | 0.931 | 0.915 |
| gemma4:12b 4-bit | 0.883 | 0.912 | 0.897 |
| qwen3:8b | 0.837 | 0.833 | 0.835 |

## What has to change on the server

1. **Ollama 0.30.9 or newer.** Gemma 4 does not load on older versions. The script
   checks this and stops with a message if the version is too old. See "Upgrading
   Ollama" below.
2. **About 13 GB of free disk** for the model (8 GB for the 4-bit version). The script
   downloads it.
3. **Nothing else.** The application image (0.8.4) and `.env` stay as they are, and no
   new release is needed.

## Upgrading Ollama

Ollama was installed natively with its install script (README.md, Step 1). Upgrading
means running the same script again. It needs `sudo` and takes a few minutes. The
application is unavailable for a minute while Ollama restarts.

**1. Check the current version and make sure nothing is running:**

```bash
curl -s http://localhost:11434/api/version     # e.g. {"version":"0.30.4"}
ollama ps                                      # no extraction should be running
docker compose stop open-webui                 # optional: keep users out meanwhile
```

**2. Note your Ollama settings, to check them afterwards:**

```bash
systemctl cat ollama | grep Environment
# Environment="OLLAMA_HOST=0.0.0.0:11434"
# Environment="OLLAMA_NUM_PARALLEL=1"
```

**3. Install the new version.** Run the install script again. It replaces the program
and keeps your settings and downloaded models:

```bash
curl -fsSL https://ollama.com/install.sh | sh
```

To install a specific, tested version instead of the latest, set `OLLAMA_VERSION`. The
model comparison ran on 0.40.18.

```bash
curl -fsSL https://ollama.com/install.sh | OLLAMA_VERSION=0.40.18 sh
```

**4. Restart and check:**

```bash
sudo systemctl daemon-reload
sudo systemctl restart ollama
curl -s http://localhost:11434/api/version     # the new version
systemctl cat ollama | grep Environment        # the same two lines as in step 2
ollama list                                    # qwen3:8b and nomic-embed-text still there
```

If the two `Environment` lines are missing, add them again with
`sudo systemctl edit ollama` (README.md, Step 1) and restart. Without
`OLLAMA_HOST=0.0.0.0`, the application cannot reach Ollama.

**5. Check that the application still works:**

```bash
docker compose start open-webui                # if you stopped it in step 1
docker compose run --rm clinical-api python -c "import urllib.request,os; print(urllib.request.urlopen(os.environ['OLLAMA_HOST']+'/api/tags').status)"
# prints 200
```

Then ask one question in the web UI and run `ollama ps` while it answers. `qwen3:8b`
should show `100% GPU`.

**Going back to the old version.** If something does not work, reinstall the previous
version the same way, e.g. `curl -fsSL https://ollama.com/install.sh | OLLAMA_VERSION=0.30.4 sh`,
then restart as in step 4.

## How to run it

Get the script once (in the `clinical-notes-processor` folder):

```bash
base="https://raw.githubusercontent.com/Feder8-Platform/Feder8-Setup/main/local-installation/clinical-notes-processor"
curl -fsSL "$base/rerun-specialty-extraction.sh" -o rerun-specialty-extraction.sh
curl -fsSL "$base/RERUN_SPECIALTY_MODEL.md" -o RERUN_SPECIALTY_MODEL.md
chmod +x rerun-specialty-extraction.sh
```

**1. Check, which changes nothing.** This takes a few minutes, plus the download the
first time:

```bash
./rerun-specialty-extraction.sh --check
```

It checks Docker and the Ollama version and downloads the model. It then loads the
model with the 16384-token context and the embedding model, and measures the GPU. The
model must run 100% on the GPU, with at most 14.5 GB of the T4's memory in use. The
last line says which model will be used.

**2. Run it.**

```bash
./rerun-specialty-extraction.sh
```

The script shows what it will do and asks for confirmation. Then it:
1. makes a backup of the database in the `registry-data` volume;
2. pauses the web UI (`open-webui`), so nobody loads a second model on the GPU during
   the run;
3. re-extracts every patient's visits, in the background. **You can close the SSH
   session.**
4. restarts the web UI and writes `run-statistics-<date>.txt` (counts only).

It prints the log file name. To follow the run:

```bash
tail -f extraction-gemma4_12b-it-q8_0-<date>.log
grep -c ': complete (' extraction-gemma4_12b-it-q8_0-<date>.log    # patients done
```

**Expected duration:** about 15–25 hours for all 51 patients, compared with 13 hours
with qwen3:8b. This is an estimate from laptop measurements, so the first hours of the
log give the real pace. Plan for a weekend; the web UI is unavailable during the run.

| Option | Effect |
|---|---|
| `--check` | Only the checks, download and GPU measurement |
| `--model TAG` | Another Ollama tag, e.g. `gemma4:12b-it-q4_K_M` (no automatic fallback) |
| `--patient-id ID` | Only this patient (repeatable), e.g. a test on one patient first |
| `--keep-app-running` | Do not pause the web UI (a second model may then slow the run) |
| `--foreground` | Run in this terminal instead of in the background |
| `--yes` | Do not ask for confirmation |

To stop a run: `docker stop cnp-specialty-rerun`. Patients that already finished keep
their new rows, the others keep their old rows, and the web UI is restarted.

If a patient fails, for example because Ollama restarted, that patient keeps their old
rows. The log then shows a `FAILED` line. Run the script again with
`--patient-id <that id>`.

## After the run

**Check the result.**
- `run-statistics-<date>.txt` reports the visits per patient, the share with a date and
  the run time. Section 3 should name the Gemma model.
- Compare with the earlier `run-statistics` file from the qwen3:8b run.
- Export the new rows for the clinical review as usual:
  `docker compose run --rm clinical-api python -m scripts.export_csv`.

**Important: keep the new rows from being overwritten.** The visit rows record which
model made them, and `.env` still says `CLINICAL_OLLAMA_MODEL=qwen3:8b`. The following
commands would see the Gemma rows as out of date and redo them with qwen3:8b:
- `scripts.extract` without flags;
- `scripts.extract --force` or `--force-specialty-dates`;
- `./preprocess-data.sh`.

To keep the Gemma results:
- For new or changed notes, run `scripts.ingest` as usual, then
  `./rerun-specialty-extraction.sh --patient-id <id>` for the visits.
- Run the yes/no variables only with
  `docker compose run --rm clinical-api python -m scripts.extract --force-variable NAME`.
  That still re-checks the visits, so follow it with this script.

**Going back to the qwen3:8b rows.** The backup holds the complete database as it was
before the run. Its path is saved in `.last-specialty-rerun-backup`. To restore it:

```bash
b=$(cat .last-specialty-rerun-backup)
docker compose stop clinical-api open-webui
docker compose run --rm -T clinical-api sh -c \
  "cp '$b' /data/registry/registry.db && rm -f /data/registry/registry.db-wal /data/registry/registry.db-shm"
docker compose start clinical-api open-webui
```

The backup stays in the volume until you delete it. It holds the notes and quotes, so it
must stay on the server like the database itself.

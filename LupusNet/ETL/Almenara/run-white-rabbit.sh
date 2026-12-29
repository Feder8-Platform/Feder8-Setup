#!/usr/bin/env bash
#
# Scans all .csv files in a data folder with OHDSI White Rabbit and writes
# the scan report to that same folder, with the current date in its name
# (for example ScanReport_20261229.xlsx).
#
# Usage: ./run-white-rabbit.sh
# Needs: Java 8 or higher, curl, unzip and an internet connection.

set -euo pipefail

VERSION="1.0.0"
URL="https://github.com/OHDSI/WhiteRabbit/releases/download/v${VERSION}/WhiteRabbit_v${VERSION}.zip"
SHA256="df4af3fb54474526a14727cc0dbb4b50eb98db6b47d976ebe973898f9bcccc2d"
REPORT_NAME="ScanReport.xlsx"

fail() {
  echo "Error: $*" >&2
  exit 1
}

# --- Check the required programs ---------------------------------------------

for program in curl unzip; do
  command -v "$program" >/dev/null 2>&1 || fail "$program is not installed."
done

if [ -n "${JAVA_HOME:-}" ]; then
  java_program="$JAVA_HOME/bin/java"
else
  java_program="java"
fi
"$java_program" -version >/dev/null 2>&1 || fail "Java was not found. Install Java 8 or higher."

# --- Ask for the data folder -------------------------------------------------

default_folder="$PWD/data"
read -r -p "Data folder [$default_folder]: " data_folder || true
data_folder="${data_folder:-$default_folder}"
case "$data_folder" in
  "~" | "~/"*) data_folder="$HOME${data_folder#\~}" ;;
esac
[ -d "$data_folder" ] || fail "Folder not found: $data_folder"
data_folder="$(cd "$data_folder" && pwd)"
[ -w "$data_folder" ] || fail "No permission to write the report to: $data_folder"

csv_count=0
for file in "$data_folder"/*.csv; do
  [ -f "$file" ] || continue
  csv_count=$((csv_count + 1))
done
[ "$csv_count" -gt 0 ] || fail "No .csv files found in: $data_folder"

# --- Ask for the delimiter ---------------------------------------------------

read -r -p "Delimiter, a single character or the word tab [tab]: " delimiter || true
case "${delimiter:-tab}" in
  [Tt][Aa][Bb] | '\t') delimiter="tab" ;;
  ?) ;;
  *) fail "The delimiter must be a single character or the word tab." ;;
esac

# --- Download White Rabbit to a temporary folder (removed afterwards) --------

temp_folder="$(mktemp -d)"
trap 'rm -rf "$temp_folder"' EXIT

echo "Downloading White Rabbit $VERSION..."
curl --fail --location --silent --show-error --output "$temp_folder/WhiteRabbit.zip" "$URL" \
  || fail "The download failed: $URL"

if command -v sha256sum >/dev/null 2>&1; then
  checksum="$(sha256sum "$temp_folder/WhiteRabbit.zip")"
else
  checksum="$(shasum -a 256 "$temp_folder/WhiteRabbit.zip")"
fi
[ "${checksum%% *}" = "$SHA256" ] || fail "The downloaded file is not the expected one (checksum differs)."

unzip -q "$temp_folder/WhiteRabbit.zip" -d "$temp_folder"

# --- Write the White Rabbit settings -----------------------------------------

# White Rabbit drops everything after the last # on a line. The closing # keeps
# a folder name or delimiter that contains a # intact.
cat > "$temp_folder/WhiteRabbit.ini" <<EOF
WORKING_FOLDER = $data_folder #
DATA_TYPE = Delimited text files
DELIMITER = $delimiter #
TABLES_TO_SCAN = *
SCAN_FIELD_VALUES = yes
MIN_CELL_COUNT = 5
MAX_DISTINCT_VALUES = 1000
ROWS_PER_TABLE = 100000
CALCULATE_NUMERIC_STATS = no
NUMERIC_STATS_SAMPLER_SIZE = 500
EOF

# --- Run the scan ------------------------------------------------------------

report="$data_folder/$REPORT_NAME"
if [ -e "$report" ]; then
  backup="$data_folder/ScanReport_$(date +%Y%m%d_%H%M%S).xlsx"
  mv "$report" "$backup"
  echo "The previous report was kept as: $backup"
fi

echo "Scanning $csv_count file(s) in $data_folder..."
sh "$temp_folder/WhiteRabbit_v${VERSION}/bin/whiteRabbit" -ini "$temp_folder/WhiteRabbit.ini" \
  || fail "White Rabbit stopped with an error."
[ -s "$report" ] || fail "White Rabbit did not create a scan report."

# White Rabbit always uses the same file name, so add the date afterwards.
# If there already is a report from today, add the time as well.
dated_report="$data_folder/ScanReport_$(date +%Y%m%d).xlsx"
if [ -e "$dated_report" ]; then
  dated_report="$data_folder/ScanReport_$(date +%Y%m%d_%H%M%S).xlsx"
fi
mv "$report" "$dated_report"

echo "Done. Scan report: $dated_report"

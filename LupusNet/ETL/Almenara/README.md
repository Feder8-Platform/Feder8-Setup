# How to execute the ETL for Almenara

## Prerequisites
1. Docker is installed and running.
2. The user has access to the LupusNet Harbor repository containing the ETL image.
3. The OMOP CDM database is running in a Docker container named `postgres`:
   * Check this by running `docker ps`. You should see the `postgres` container listed as running and healthy.
4. Two tab-delimited CSV files named `criteria.csv` and `visit.csv` contain the source data. 

## Execution steps
1. Open a terminal window 
2. Create a new directory for the ETL script execution, e.g.:
   * `mkdir etl_almenara`
   * `cd etl_almenara`
3. Download the ETL run script:
   * Linux/MacOS:
      ```
      curl -L https://raw.githubusercontent.com/Feder8-Platform/Feder8-Setup/main/LupusNet/ETL/Almenara/runETL.sh --output runETL.sh  && chmod +x runETL.sh
     ```
   * Windows:
     ```
     curl -L https://raw.githubusercontent.com/Feder8-Platform/Feder8-Setup/main/LupusNet/ETL/Almenara/runETL.cmd --output runETL.cmd
     ```
4. Execute the 'runETL' script by running `./runETL.sh` (Linux/MacOS) or `.\runETL.cmd` (Windows) from inside the directory where the script is located.
5. The script will ask for:
    * the ETL image tag (press Enter to use `latest`)
    * the path to the folder that contains the input data files
    * the log verbosity level, `INFO` or `DEBUG` (press Enter to use `INFO`)
    * the date when the source data was exported (yyyy-mm-dd)
6. The script will run the ETL code and show the output of the code

Please review the reports created by the script. Confirm that no patient-level information was written out before sharing them.

# How to scan the source data with White Rabbit

[White Rabbit](https://github.com/OHDSI/WhiteRabbit) is an OHDSI tool that describes the structure and content of the source data: the tables, the columns and the values that occur in them. The script below runs it on all `.csv` files in a folder and creates an Excel report. It does not change the source data, and the scan does not need Docker or the OMOP CDM database.

## Prerequisites
1. A Linux or MacOS computer. There is no Windows version of this script.
2. Java 8 or higher is installed. Check this by running `java -version`.
3. `curl` and `unzip` are installed.
4. There is an internet connection. The script downloads White Rabbit and removes it again afterwards.
5. The source data `.csv` files are together in one folder, and you have permission to write to that folder.

## Execution steps
1. Open a terminal window
2. Create a new directory for the script, e.g.:
   * `mkdir white_rabbit_almenara`
   * `cd white_rabbit_almenara`
3. Download the script:
   ```
   curl -L https://raw.githubusercontent.com/Feder8-Platform/Feder8-Setup/main/LupusNet/ETL/Almenara/run-white-rabbit.sh --output run-white-rabbit.sh  && chmod +x run-white-rabbit.sh
   ```
4. Execute the script by running `./run-white-rabbit.sh` from inside the directory where the script is located.
5. The script will ask for:
    * the path to the folder that contains the `.csv` files (press Enter to use the `data` folder inside the current directory)
    * the delimiter, which is the character that separates the columns in the files (press Enter for tab)
6. The script will run the scan and save the report in the same folder as the `.csv` files, with the current date in its name, e.g. `ScanReport_20261229.xlsx`.

The report contains values taken from the source data. Values that occur fewer than 5 times in a column are left out, but please still review the report and confirm that it contains no patient-level information before sharing it.

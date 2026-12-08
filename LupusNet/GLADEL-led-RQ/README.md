# How to execute the GLADEL-led research question script

Feasibility analysis of clinically quiescent SLE patients, by serology status, and their follow-up data across LupusNet sites.

## Prerequisites
1. The local installation for LupusNet is installed and running
2. The user has access to the LupusNet Harbor repository
3. The `lupus_sledai` table is available in the results schema of the local LupusNet database

## Execution steps
1. Open a terminal window
2. Download the 'GLADEL-led RQ' run script:
    * Linux:
      ```
      curl -L https://raw.githubusercontent.com/Feder8-Platform/Feder8-Setup/main/LupusNet/GLADEL-led-RQ/run-gladel-led-rq.sh --output run-gladel-led-rq.sh  && chmod +x run-gladel-led-rq.sh
      ```
    * Windows:
      ```
      curl -L https://raw.githubusercontent.com/Feder8-Platform/Feder8-Setup/main/LupusNet/GLADEL-led-RQ/run-gladel-led-rq.cmd --output run-gladel-led-rq.cmd
      ```
3. Execute the script (from the directory where the script is downloaded)
    * Linux:
      ```
      ./run-gladel-led-rq.sh
      ```
    * Windows:
      ```
      run-gladel-led-rq.cmd
      ```
4. The script will run the GLADEL-led RQ feasibility analysis and show the output of the code
5. The result file `GladelRQ-feasibility.xlsx` will be available in a subfolder 'results'

### Gladel 1.0

For the Gladel 1.0 database, use the dedicated run script instead (Linux only):

1. Open a terminal window
2. Download the 'GLADEL-led RQ Gladel 1.0' run script:
   ```
   curl -L https://raw.githubusercontent.com/Feder8-Platform/Feder8-Setup/main/LupusNet/GLADEL-led-RQ/run-gladel-led-rq-gladel-1.0.sh --output run-gladel-led-rq-gladel-1.0.sh  && chmod +x run-gladel-led-rq-gladel-1.0.sh
   ```
3. Execute the script (from the directory where the script is downloaded)
   ```
   ./run-gladel-led-rq-gladel-1.0.sh
   ```
4. The script will run the GLADEL-led RQ feasibility analysis and show the output of the code
5. The result file `GladelRQ-feasibility.xlsx` will be available in a subfolder 'results'

Please review the log and result file created by the script before sharing. 

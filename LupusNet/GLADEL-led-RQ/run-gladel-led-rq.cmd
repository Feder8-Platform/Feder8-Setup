@ECHO off

SET REGISTRY=harbor.lupusnet.org
SET REPOSITORY=distributed-analytics
SET IMAGE=gladel-led-rq
SET TAG=1.0.0

echo "Docker login @ %REGISTRY%"
docker login %REGISTRY%

echo "Pull image"
docker pull %REGISTRY%/%REPOSITORY%/%IMAGE%:%TAG%

if not exist results mkdir results
if not exist results\errorReportSql.txt type nul > results\errorReportSql.txt

docker rm -f lupusnet-gladel-led-rq 2>nul
docker run --rm --name lupusnet-gladel-led-rq --env THERAPEUTIC_AREA=lupus --env SCRIPT_UUID=0f390ac7-92d9-4f12-a36a-58702b487d49 -v %CD%/results:/script/results -v %CD%/results/errorReportSql.txt:/errorReportSql.txt --network feder8-net %REGISTRY%/%REPOSITORY%/%IMAGE%:%TAG%

#!/usr/bin/env bash
set -eux

REGISTRY=harbor.lupusnet.org
REPOSITORY=distributed-analytics
IMAGE=gladel-led-rq
TAG=1.0.0

echo "Docker login @ $REGISTRY"
docker login $REGISTRY

echo "Pull image"
docker pull $REGISTRY/$REPOSITORY/$IMAGE:$TAG

mkdir -p $PWD/results
touch $PWD/results/errorReportSql.txt

docker rm -f lupusnet-gladel-led-rq 2>/dev/null || true

docker run --rm --name lupusnet-gladel-led-rq \
--env THERAPEUTIC_AREA=lupus --env ORGANIZATION="gladel 1.0" --env SCRIPT_UUID=0f390ac7-92d9-4f12-a36a-58702b487d49 \
-v $PWD/results:/script/results \
--network feder8-net \
$REGISTRY/$REPOSITORY/$IMAGE:$TAG

#!/usr/bin/env bash
# Builds OSRM road-routing data for Bangladesh from OpenStreetMap (free).
# Needs Docker, ~1 GB download space and ~6 GB free RAM; takes 10-20 minutes.
# Then run: docker compose --profile osrm up -d   and set OSRM_URL=http://localhost:5000
set -euo pipefail

cd "$(dirname "$0")/.."
DATA=data/osrm
IMAGE=ghcr.io/project-osrm/osrm-backend:v6.0.0
PBF=bangladesh-latest.osm.pbf
mkdir -p "$DATA"

if [ ! -f "$DATA/$PBF" ]; then
  echo "Downloading the Bangladesh map from Geofabrik..."
  curl -fL -o "$DATA/$PBF" "https://download.geofabrik.de/asia/$PBF"
fi

# car.lua is the closest stock profile for motorbikes and cars on Dhaka roads.
docker run --rm -t -v "$PWD/$DATA:/data" "$IMAGE" osrm-extract -p /opt/car.lua "/data/$PBF"
docker run --rm -t -v "$PWD/$DATA:/data" "$IMAGE" osrm-partition /data/bangladesh-latest.osrm
docker run --rm -t -v "$PWD/$DATA:/data" "$IMAGE" osrm-customize /data/bangladesh-latest.osrm

echo "Done. Start it with: docker compose --profile osrm up -d"
echo "Test: curl 'http://localhost:5000/route/v1/driving/90.4348,23.7104;90.4078,23.7925?overview=false'"

#!/bin/bash

set -e

CONTAINER_NAME=$1
LINK_CLIENT_WG_PUBKEY=$2
GATEWAY_NETWORK=$3

# create gateway-link container
CONTAINER_ID=$(docker run --pull=never --name $CONTAINER_NAME --network $GATEWAY_NETWORK -p 18521/udp --cap-add NET_ADMIN --restart unless-stopped -it -e LINK_CLIENT_WG_PUBKEY=$LINK_CLIENT_WG_PUBKEY -d localhost/gateway-link:latest)
# get randomly assigned WireGuard port
WIREGUARD_PORT=$(docker port $CONTAINER_NAME 18521/udp| head -n 1| sed "s/0\.0\.0\.0://")

docker rm -f $CONTAINER_ID > /dev/null 2>&1

# create gateway-link container
CONTAINER_ID=$(docker run --pull=never --name $CONTAINER_NAME --network $GATEWAY_NETWORK -p $WIREGUARD_PORT:18521/udp --cap-add NET_ADMIN --restart unless-stopped -it -e LINK_CLIENT_WG_PUBKEY=$LINK_CLIENT_WG_PUBKEY -d localhost/gateway-link:latest)
# the entrypoint writes the private and preshared keys first thing; give it a moment
for _ in $(seq 1 20); do
  docker exec $CONTAINER_NAME test -s /etc/wireguard/link0.psk && break
  sleep 0.5
done
# get gateway-link WireGuard pubkey and the link's preshared key
GATEWAY_LINK_WG_PUBKEY=$(docker exec $CONTAINER_NAME bash -c 'cat /etc/wireguard/link0.key |wg pubkey')
GATEWAY_LINK_WG_PSK=$(docker exec $CONTAINER_NAME cat /etc/wireguard/link0.psk)
# get randomly assigned WireGuard port
#WIREGUARD_PORT=$(docker port $CONTAINER_NAME 18521/udp| head -n 1| sed "s/0\.0\.0\.0://")

echo "$GATEWAY_LINK_WG_PUBKEY $WIREGUARD_PORT $GATEWAY_LINK_WG_PSK"

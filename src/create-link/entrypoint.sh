#!/bin/bash
# usage: create-link.sh root@gateway.selfhosted.pub selfhosted.pub nginx:80

set -e

function fqdn_to_container_name() {
    local fqdn="$1"

    # Check if the FQDN is non-empty
    if [[ -z "$fqdn" ]]; then
        echo "Error: No FQDN provided."
        return 1
    fi

    # Replace all dots with dashes, lowercase (docker names, gateway-link-command)
    CONTAINER_NAME="${fqdn//./-}"
    CONTAINER_NAME="${CONTAINER_NAME,,}"

    echo "$CONTAINER_NAME"
}

SSH_HOST=$1
SSH_PORT=22
GATEWAY_NETWORK=${GATEWAY_NETWORK:-gateway}

# split port from SSH_HOST if SSH_HOST contains :
if [[ $SSH_HOST == *":"* ]]; then
  IFS=':' read -ra ADDR <<< "$SSH_HOST"
  SSH_HOST=${ADDR[0]}
  SSH_PORT=${ADDR[1]}
fi

export LINK_DOMAIN=$2
export EXPOSE=$3
GATEWAY_CLIENT_WG_PRIVKEY=$(wg genkey)
export GATEWAY_CLIENT_WG_PRIVKEY
# Nginx uses Docker DNS resolver for dynamic mapping of LINK_DOMAIN to link container hostnames, see nginx/*.conf
# This is the magic.
# NOTE: All traffic for `*.subdomain.domain.tld`` will be routed to the container named `subdomain-domain-tld``
# Also supports `subdomain.domain.tld` as well as apex `domain.tld`
# *.domain.tld should resolve to the Gateway's access IPv4 address
CONTAINER_NAME=$(fqdn_to_container_name "$LINK_DOMAIN")
export CONTAINER_NAME

# WireGuard endpoint: the ssh target is the gateway, so use its address. Not the DNS of LINK_DOMAIN, which is a
# Cloudflare IP when the domain is proxied. GATEWAY_ENDPOINT_HOST overrides (e.g. ssh through a jump host).
GATEWAY_HOST=${GATEWAY_ENDPOINT_HOST:-${SSH_HOST#*@}}
GATEWAY_IP=$(getent ahostsv4 "$GATEWAY_HOST" | awk '{print $1; exit}')

LINK_CLIENT_WG_PUBKEY=$(echo $GATEWAY_CLIENT_WG_PRIVKEY|wg pubkey)

SSH_OPTS=(-o LogLevel=ERROR -o StrictHostKeyChecking=accept-new -p "$SSH_PORT")
# known_hosts mounted read-only by `make link`: a gateway whose host key changed is rejected, unknown ones are trusted on first use
if [[ -f /run/secrets/known_hosts ]]; then
  cp /run/secrets/known_hosts /root/.ssh/known_hosts
fi
# dedicated gateway key mounted read-only by `make link SSH_KEY=...`, copied so ssh accepts its permissions.
# IdentitiesOnly: offer only this key, also when it is loaded in the forwarded ssh-agent (passphrase-protected keys)
if [[ -f /run/secrets/ssh_key ]]; then
  install -m 600 /run/secrets/ssh_key /root/.ssh/gateway_key
  SSH_OPTS+=(-i /root/.ssh/gateway_key -o IdentitiesOnly=yes)
fi

LINK_ENV=$(ssh "${SSH_OPTS[@]}" $SSH_HOST "bash -s" -- < ./remote.sh $CONTAINER_NAME $LINK_CLIENT_WG_PUBKEY $GATEWAY_NETWORK)

# convert to array
RESULT=($LINK_ENV)

export GATEWAY_LINK_WG_PUBKEY="${RESULT[0]}"
export GATEWAY_ENDPOINT="${GATEWAY_IP}:${RESULT[1]}"
# empty from a gateway whose remote.sh predates preshared keys; the client link then runs without one
export GATEWAY_LINK_WG_PSK="${RESULT[2]:-}"

# save snippet variables to .env file: it holds the client's WireGuard private key, so owner-only, and owned by the
# caller (WORKDIR_OWNER=uid:gid, set by `make link`) instead of root
(umask 077; cat link-compose-snippet.env | envsubst > "/workdir/${CONTAINER_NAME}.env")
if [[ -n "${WORKDIR_OWNER:-}" ]]; then
  chown "$WORKDIR_OWNER" "/workdir/${CONTAINER_NAME}.env"
fi
echo "# docker compose --env-file ./${CONTAINER_NAME}.env ..."

cat link-compose-snippet.yml | envsubst

# TODO add support for WireGuard config output
# Fractal Networks is hiring: jobs@fractalnetworks.co

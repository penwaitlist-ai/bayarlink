#!/usr/bin/env bash
# Deploy BayarLink to QDay Aevum Testnet (chain 44005) — ONE command once the
# deployer wallet holds tQDAY (gas) from the faucet.
#
# Usage:
#   DEPLOYER_KEY_FILE=/path/to/keyfile bash scripts/deploy-aevum.sh
#
# The key file must contain ONLY the deployer's private key (0x...), mode 600,
# and must never be committed. The deployer needs only a small amount of
# tQDAY: deployment costs well under 0.01 tQDAY at ~1 gwei.
set -euo pipefail
export PATH="$PATH:$HOME/.foundry/bin"

RPC=https://rpc-test.qday.info
EXPLORER=https://explorer-test.qday.info
TUSD8=0x456569838f1d43009A91ebA4263147Afd7233483

: "${DEPLOYER_KEY_FILE:?set DEPLOYER_KEY_FILE to the file holding the deployer private key}"
KEY=$(tr -d ' \n' < "$DEPLOYER_KEY_FILE")
DEPLOYER=$(cast wallet address --private-key "$KEY")
echo "deployer: $DEPLOYER"
echo "tQDAY balance: $(cast balance $DEPLOYER --rpc-url $RPC) wei"
echo "tUSD8 balance: $(cast call $TUSD8 'balanceOf(address)(uint256)' $DEPLOYER --rpc-url $RPC)"

cd "$(dirname "$0")/.."
forge build --silent

# NOTE: --constructor-args must come LAST (forge create treats everything
# after it as constructor arguments).
OUT=$(forge create contracts/BayarLink.sol:BayarLink --broadcast --rpc-url $RPC --private-key "$KEY" --legacy --constructor-args $TUSD8)
echo "$OUT"
ADDR=$(echo "$OUT" | awk '/Deployed to/{print $3}')
TX=$(echo "$OUT" | awk '/Transaction hash/{print $3}')
echo
echo "BayarLink deployed: $ADDR"
echo "Explorer:           $EXPLORER/address/$ADDR"
echo "Deploy tx:          $EXPLORER/tx/$TX"
echo
echo "Next steps:"
echo "1. Put $ADDR into web/app.js (CONFIG.CONTRACT_ADDRESS) and set START_BLOCK"
echo "   to the deployment block."
echo "2. Serve the web/ folder (e.g. GitHub Pages) — the demo is live."
echo "3. Create a first payment link from the deployer wallet and pay it from a"
echo "   second wallet to leave real activity for the judges."

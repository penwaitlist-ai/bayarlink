#!/usr/bin/env bash
# End-to-end rehearsal on a local anvil chain (Shanghai rules, like Aevum):
# deploy MockUSD8 + BayarLink, create a link, pay it from a second account,
# and read the paid status back. Uses anvil's well-known test accounts only.
#
# Usage: bash scripts/e2e-local.sh
set -euo pipefail
export PATH="$PATH:$HOME/.foundry/bin"

RPC=http://127.0.0.1:8545
# anvil default accounts (public test keys, local chain only)
MERCHANT_KEY=0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80 # 0xf39F...2266
PAYER_KEY=0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d    # 0x7099...79C8
MERCHANT=0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266
PAYER=0x70997970C51812dc3A010C7d01b50e0d17dc79C8

anvil --hardfork shanghai --silent &
ANVIL_PID=$!
trap 'kill $ANVIL_PID 2>/dev/null || true' EXIT
sleep 2

cd "$(dirname "$0")/.."
forge build --silent

echo "== deploy MockUSD8 (local stand-in for tUSD8)"
TOKEN=$(forge create test/MockUSD8.sol:MockUSD8 --broadcast --rpc-url $RPC --private-key $MERCHANT_KEY --legacy 2>/dev/null | awk '/Deployed to/{print $3}')
echo "token: $TOKEN"

echo "== deploy BayarLink"
LINKS=$(forge create contracts/BayarLink.sol:BayarLink --broadcast --rpc-url $RPC --private-key $MERCHANT_KEY --legacy --constructor-args $TOKEN 2>/dev/null | awk '/Deployed to/{print $3}')
echo "bayarlink: $LINKS"

echo "== fund payer with 100 mock tUSD8"
cast send $TOKEN "mint(address,uint256)" $PAYER 100000000 --rpc-url $RPC --private-key $MERCHANT_KEY --legacy >/dev/null

echo "== merchant creates a link for 12.50 tUSD8"
cast send $LINKS "createLink(uint256,string)" 12500000 "E2E rehearsal invoice" --rpc-url $RPC --private-key $MERCHANT_KEY --legacy >/dev/null

echo "== payer approves and pays link 1"
cast send $TOKEN "approve(address,uint256)" $LINKS 12500000 --rpc-url $RPC --private-key $PAYER_KEY --legacy >/dev/null
cast send $LINKS "pay(uint256)" 1 --rpc-url $RPC --private-key $PAYER_KEY --legacy >/dev/null

echo "== read back"
echo "isPaid(1):        $(cast call $LINKS 'isPaid(uint256)(bool)' 1 --rpc-url $RPC)"
echo "merchant balance: $(cast call $TOKEN 'balanceOf(address)(uint256)' $MERCHANT --rpc-url $RPC)"
echo "contract balance: $(cast call $TOKEN 'balanceOf(address)(uint256)' $LINKS --rpc-url $RPC)"
echo "E2E OK"

// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {BayarLink} from "../../contracts/BayarLink.sol";

/// @notice Minimal cheatcode interface (no forge-std dependency).
interface Vm {
    function prank(address msgSender) external;
}

interface IERC20Full {
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}

/// @notice Fork test against the REAL tUSD8 on QDay Aevum Testnet.
///         Run: forge test --fork-url https://rpc-test.qday.info --match-contract AevumForkTest
///         `deal` only manipulates the local fork's state; nothing is sent on-chain.
contract AevumForkTest {
    Vm internal constant vm = Vm(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    address internal constant TUSD8 = 0x456569838f1d43009A91ebA4263147Afd7233483;

    address internal payee = address(0xBEEF);
    // A real tUSD8 holder on Aevum testnet (13,145 tUSD8 at research time).
    // `prank` only impersonates it inside this local fork simulation; no real
    // transaction is ever sent and no real funds move.
    address internal payer = 0x741BB958D8172Bcc2c30aD319075e1911E46218a;

    function testFullFlowWithRealTUSD8() public {
        IERC20Full token = IERC20Full(TUSD8);
        BayarLink links = new BayarLink(TUSD8);
        require(token.balanceOf(payer) >= 12_500000, "holder balance too low");

        vm.prank(payee);
        uint256 id = links.createLink(12_500000, "Fork test invoice");

        uint256 payeeBefore = token.balanceOf(payee);
        uint256 payerBefore = token.balanceOf(payer);

        vm.prank(payer);
        token.approve(address(links), 12_500000);
        vm.prank(payer);
        links.pay(id);

        require(token.balanceOf(payee) == payeeBefore + 12_500000, "payee did not receive real tUSD8");
        require(token.balanceOf(payer) == payerBefore - 12_500000, "payer balance delta wrong");
        require(token.balanceOf(address(links)) == 0, "contract must hold nothing");
        require(links.isPaid(id), "link not marked paid");

        BayarLink.Link memory link = links.getLink(id);
        require(link.payer == payer, "payer mismatch");
        require(link.amount == 12_500000, "amount mismatch");
    }
}

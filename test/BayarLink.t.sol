// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {BayarLink} from "../contracts/BayarLink.sol";
import {MockUSD8} from "./MockUSD8.sol";

/// @notice Minimal cheatcode interface (avoids a forge-std dependency so the
///         repo builds fully offline with only Foundry installed).
interface Vm {
    function prank(address msgSender) external;
    function expectRevert(bytes calldata revertData) external;
    function expectRevert() external;
}

/// @notice Unit tests for BayarLink. Run with `forge test`.
contract BayarLinkTest {
    Vm internal constant vm = Vm(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    MockUSD8 internal token;
    BayarLink internal links;

    address internal payee = address(0xBEEF);
    address internal payer = address(0xCAFE);
    address internal stranger = address(0xD00D);

    function setUp() public {
        token = new MockUSD8();
        links = new BayarLink(address(token));
        token.mint(payer, 1_000_000000); // 1,000 mock tUSD8
    }

    // --- helpers -----------------------------------------------------------
    function assertEq(uint256 a, uint256 b, string memory what) internal pure {
        require(a == b, what);
    }

    function assertEq(address a, address b, string memory what) internal pure {
        require(a == b, what);
    }

    function assertTrue(bool x, string memory what) internal pure {
        require(x, what);
    }

    function _createAsPayee(uint256 amount, string memory note) internal returns (uint256) {
        vm.prank(payee);
        return links.createLink(amount, note);
    }

    // --- tests -------------------------------------------------------------
    function testCreateLinkStoresFields() public {
        uint256 id = _createAsPayee(25_000000, "Logo design");
        BayarLink.Link memory link = links.getLink(id);
        assertEq(link.payee, payee, "payee");
        assertEq(link.amount, 25_000000, "amount");
        assertTrue(!link.paid, "not paid");
        assertTrue(!link.cancelled, "not cancelled");
        assertEq(links.nextLinkId(), 2, "next id");
    }

    function testCreateLinkZeroAmountReverts() public {
        vm.prank(payee);
        vm.expectRevert();
        links.createLink(0, "free?");
    }

    function testPayMovesFundsDirectlyToPayee() public {
        uint256 id = _createAsPayee(40_000000, "Consulting");
        uint256 payeeBefore = token.balanceOf(payee);

        vm.prank(payer);
        token.approve(address(links), 40_000000);
        vm.prank(payer);
        links.pay(id);

        assertEq(token.balanceOf(payee), payeeBefore + 40_000000, "payee received");
        assertEq(token.balanceOf(address(links)), 0, "contract holds nothing");
        BayarLink.Link memory link = links.getLink(id);
        assertTrue(link.paid, "marked paid");
        assertEq(link.payer, payer, "payer recorded");
        assertTrue(link.paidAt > 0, "paidAt set");
        assertTrue(links.isPaid(id), "isPaid");
    }

    function testPayTwiceReverts() public {
        uint256 id = _createAsPayee(10_000000, "Gig");
        vm.prank(payer);
        token.approve(address(links), 20_000000);
        vm.prank(payer);
        links.pay(id);

        vm.prank(payer);
        vm.expectRevert();
        links.pay(id);
    }

    function testPayWithoutAllowanceReverts() public {
        uint256 id = _createAsPayee(10_000000, "Gig");
        vm.prank(stranger);
        vm.expectRevert();
        links.pay(id);
        assertTrue(!links.isPaid(id), "still unpaid");
    }

    function testPayUnknownLinkReverts() public {
        vm.prank(payer);
        vm.expectRevert();
        links.pay(999);
    }

    function testCancelByPayeeBlocksPayment() public {
        uint256 id = _createAsPayee(10_000000, "Gig");
        vm.prank(payee);
        links.cancelLink(id);

        vm.prank(payer);
        token.approve(address(links), 10_000000);
        vm.prank(payer);
        vm.expectRevert();
        links.pay(id);
    }

    function testCancelByStrangerReverts() public {
        uint256 id = _createAsPayee(10_000000, "Gig");
        vm.prank(stranger);
        vm.expectRevert();
        links.cancelLink(id);
    }

    function testCancelAfterPayReverts() public {
        uint256 id = _createAsPayee(10_000000, "Gig");
        vm.prank(payer);
        token.approve(address(links), 10_000000);
        vm.prank(payer);
        links.pay(id);

        vm.prank(payee);
        vm.expectRevert();
        links.cancelLink(id);
    }

    function testAnyoneCanPaySomeoneElsesLink() public {
        // A link is an invoice: any wallet may settle it for the payer field.
        uint256 id = _createAsPayee(5_000000, "Coffee tab");
        token.mint(stranger, 5_000000);
        vm.prank(stranger);
        token.approve(address(links), 5_000000);
        vm.prank(stranger);
        links.pay(id);
        BayarLink.Link memory link = links.getLink(id);
        assertEq(link.payer, stranger, "stranger recorded as payer");
    }
}

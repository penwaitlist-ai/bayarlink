// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @notice Minimal ERC-20 interface (only what BayarLink needs).
interface IERC20 {
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

/// @title BayarLink — non-custodial stablecoin payment links on QDay Aevum Testnet
/// @notice A payee creates a payment link for an exact amount of a stablecoin
///         (tUSD8). A payer opens the link and pays; the token moves directly
///         from the payer to the payee inside the same transaction. This
///         contract never holds funds, has no owner, no admin functions and
///         no way to withdraw anything. The `LinkPaid` event is the receipt.
contract BayarLink {
    struct Link {
        address payee; // who gets paid (the link creator)
        uint256 amount; // exact amount of `token` to pay, in token base units
        string note; // human-readable note shown to the payer
        bool paid; // true once the link has been paid in full
        address payer; // who paid (address(0) until paid)
        uint64 paidAt; // payment timestamp (0 until paid)
        bool cancelled; // true if the payee cancelled the link before payment
    }

    /// @notice The stablecoin this instance settles in (tUSD8 on Aevum).
    IERC20 public immutable token;

    /// @notice Next link id to be issued. Ids start at 1.
    uint256 public nextLinkId = 1;

    mapping(uint256 => Link) private _links;

    event LinkCreated(uint256 indexed linkId, address indexed payee, uint256 amount, string note);
    event LinkPaid(uint256 indexed linkId, address indexed payer, address indexed payee, uint256 amount);
    event LinkCancelled(uint256 indexed linkId, address indexed payee);

    error ZeroAmount();
    error LinkNotFound(uint256 linkId);
    error LinkAlreadyPaid(uint256 linkId);
    error LinkCancelledError(uint256 linkId);
    error NotPayee(uint256 linkId);
    error TransferFailed();

    constructor(address token_) {
        if (token_ == address(0)) revert ZeroAmount();
        token = IERC20(token_);
    }

    /// @notice Create a payment link for an exact `amount` of `token`.
    /// @param amount Amount in token base units (tUSD8 has 6 decimals).
    /// @param note Short note shown to the payer (may be empty).
    /// @return linkId The id of the new link; share it as a URL or QR code.
    function createLink(uint256 amount, string calldata note) external returns (uint256 linkId) {
        if (amount == 0) revert ZeroAmount();
        linkId = nextLinkId++;
        Link storage link = _links[linkId];
        link.payee = msg.sender;
        link.amount = amount;
        link.note = note;
        emit LinkCreated(linkId, msg.sender, amount, note);
    }

    /// @notice Pay a link in full. The exact amount moves from the caller to
    ///         the payee in this transaction; the contract keeps nothing.
    ///         The caller must have approved this contract for the amount.
    function pay(uint256 linkId) external {
        Link storage link = _links[linkId];
        if (link.payee == address(0)) revert LinkNotFound(linkId);
        if (link.cancelled) revert LinkCancelledError(linkId);
        if (link.paid) revert LinkAlreadyPaid(linkId);

        // Effects before interaction (checks-effects-interactions).
        link.paid = true;
        link.payer = msg.sender;
        link.paidAt = uint64(block.timestamp);

        bool ok = token.transferFrom(msg.sender, link.payee, link.amount);
        if (!ok) revert TransferFailed();

        emit LinkPaid(linkId, msg.sender, link.payee, link.amount);
    }

    /// @notice Cancel an unpaid link. Only the payee can cancel, and only
    ///         before the link is paid.
    function cancelLink(uint256 linkId) external {
        Link storage link = _links[linkId];
        if (link.payee == address(0)) revert LinkNotFound(linkId);
        if (msg.sender != link.payee) revert NotPayee(linkId);
        if (link.paid) revert LinkAlreadyPaid(linkId);
        if (link.cancelled) revert LinkCancelledError(linkId);
        link.cancelled = true;
        emit LinkCancelled(linkId, msg.sender);
    }

    /// @notice Read a link in full (used by the dashboard and the pay page).
    function getLink(uint256 linkId) external view returns (Link memory) {
        Link storage link = _links[linkId];
        if (link.payee == address(0)) revert LinkNotFound(linkId);
        return link;
    }

    /// @notice Convenience view: has this link been paid?
    function isPaid(uint256 linkId) external view returns (bool) {
        return _links[linkId].paid;
    }
}

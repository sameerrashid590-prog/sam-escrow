// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {EscrowV1} from "./EscrowV1.sol";
import {IERC20, SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

contract EscrowV2 is EscrowV1 {
    using SafeERC20 for IERC20;
    address public constant USDC = 0x1c7D4B196Cb0C7B01d743Fbc6116a902379C7238;

    // V1 records default to native ETH and no fee.
    mapping(uint256 => address) public paymentToken;
    mapping(uint256 => address) public feeRecipient;

    event TokenSelected(uint256 indexed id, address indexed token);
    event FeePaid(uint256 indexed id, address indexed recipient, uint256 amount);

    function createEscrow(address seller, address arbitrator, uint256 amount) external override returns (uint256 id) {
        id = _createEscrow(seller, arbitrator, amount);
        feeRecipient[id] = owner();
    }

    function createUSDCEscrow(address seller, address arbitrator, uint256 amount) external returns (uint256 id) {
        if (block.chainid != 11155111 || USDC.code.length == 0) {
            revert InvalidAddress();
        }

        id = _createEscrow(seller, arbitrator, amount);

        feeRecipient[id] = owner();

        paymentToken[id] = USDC;

        emit TokenSelected(id, USDC);
    }

    // Deposit ETH or ERC20
    function depositFunds(uint256 id) external payable override nonReentrant escrowExists(id) onlyBuyer(id) {
        Escrow storage e = escrows[id];

        if (e.status != Status.Created) {
            revert InvalidStatus();
        }

        IERC20 token = IERC20(paymentToken[id]);

        if (address(token) == address(0)) {
            if (msg.value != e.amount) {
                revert IncorrectDeposit();
            }
        } else {
            if (msg.value != 0) {
                revert IncorrectDeposit();
            }

            uint256 beforeBalance = token.balanceOf(address(this));

            token.safeTransferFrom(msg.sender, address(this), e.amount);

            if (token.balanceOf(address(this)) != beforeBalance + e.amount) {
                revert IncorrectDeposit();
            }
        }

        e.status = Status.Funded;

        emit FundsDeposited(id, e.amount);
    }

    // Release funds with 1% platform fee
    function _releaseFunds(uint256 id) internal override {
        Escrow storage e = escrows[id];

        address recipient = feeRecipient[id];

        uint256 fee = recipient == address(0) ? 0 : e.amount / 100;

        e.status = Status.Released;

        emit FundsReleased(id, e.seller, e.amount - fee);

        _pay(id, e.seller, e.amount - fee);

        if (fee > 0) {
            _pay(id, recipient, fee);

            emit FeePaid(id, recipient, fee);
        }
    }

    // Full refund without platform fee
    function _refundBuyer(uint256 id) internal override {
        Escrow storage e = escrows[id];

        e.status = Status.Refunded;

        emit BuyerRefunded(id, e.buyer, e.amount);

        _pay(id, e.buyer, e.amount);
    }

    // Shared payment function
    function _pay(uint256 id, address recipient, uint256 amount) internal {
        address token = paymentToken[id];

        if (token == address(0)) {
            _transferETH(recipient, amount);
        } else {
            IERC20(token).safeTransfer(recipient, amount);
        }
    }

    function version() external pure override returns (uint256) {
        return 2;
    }
}

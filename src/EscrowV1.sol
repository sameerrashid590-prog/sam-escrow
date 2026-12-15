// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";

import {UUPSUpgradeable} from "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";

import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";

import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";

contract EscrowV1 is Initializable, OwnableUpgradeable, UUPSUpgradeable, ReentrancyGuardUpgradeable {
    // ==========================================
    // ERRORS
    // ==========================================

    error InvalidAddress();
    error InvalidAmount();
    error InvalidParticipants();
    error EscrowNotFound();
    error InvalidStatus();
    error NotBuyer();
    error NotSeller();
    error NotArbitrator();
    error NotParticipant();
    error IncorrectDeposit();
    error TransferFailed();

    // ==========================================
    // ENUM
    // ==========================================

    enum Status {
        Created,
        Funded,
        Accepted,
        Disputed,
        Released,
        Refunded
    }

    // ==========================================
    // STRUCT
    // ==========================================

    struct Escrow {
        address buyer;
        address seller;
        address arbitrator;
        uint256 amount;
        Status status;
        uint256 createdAt;
    }

    // ==========================================
    // STATE VARIABLES
    // ==========================================

    uint256 public escrowCount;

    mapping(uint256 => Escrow) public escrows;

    // ==========================================
    // EVENTS
    // ==========================================

    event EscrowCreated(
        uint256 indexed escrowId, address indexed buyer, address indexed seller, address arbitrator, uint256 amount
    );

    event FundsDeposited(uint256 indexed escrowId, uint256 amount);

    event EscrowAccepted(uint256 indexed escrowId);

    event FundsReleased(uint256 indexed escrowId, address indexed seller, uint256 amount);

    event DisputeRaised(uint256 indexed escrowId, address indexed raisedBy);

    event DisputeResolved(uint256 indexed escrowId, bool sellerWins);

    event BuyerRefunded(uint256 indexed escrowId, address indexed buyer, uint256 amount);

    // ==========================================
    // MODIFIERS
    // ==========================================

    modifier escrowExists(uint256 escrowId) {
        if (escrowId == 0 || escrowId > escrowCount) {
            revert EscrowNotFound();
        }
        _;
    }

    modifier onlyBuyer(uint256 escrowId) {
        if (msg.sender != escrows[escrowId].buyer) {
            revert NotBuyer();
        }
        _;
    }

    modifier onlySeller(uint256 escrowId) {
        if (msg.sender != escrows[escrowId].seller) {
            revert NotSeller();
        }
        _;
    }

    modifier onlyArbitrator(uint256 escrowId) {
        if (msg.sender != escrows[escrowId].arbitrator) {
            revert NotArbitrator();
        }
        _;
    }

    // ==========================================
    // CONSTRUCTOR
    // ==========================================

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    // ==========================================
    // INITIALIZER
    // ==========================================

    function initialize(address initialOwner) external initializer {
        __Ownable_init(initialOwner);
        __UUPSUpgradeable_init();
        __ReentrancyGuard_init();
    }

    // ==========================================
    // CREATE ESCROW
    // ==========================================

    function createEscrow(address seller, address arbitrator, uint256 amount) external virtual returns (uint256) {
        return _createEscrow(seller, arbitrator, amount);
    }

    function _createEscrow(address seller, address arbitrator, uint256 amount) internal returns (uint256 escrowId) {
        if (seller == address(0) || arbitrator == address(0) || seller == address(this) || arbitrator == address(this))
        {
            revert InvalidAddress();
        }

        if (msg.sender == seller || msg.sender == arbitrator || seller == arbitrator) {
            revert InvalidParticipants();
        }

        if (amount == 0) {
            revert InvalidAmount();
        }

        escrowCount++;

        escrowId = escrowCount;

        escrows[escrowId] = Escrow({
            buyer: msg.sender,
            seller: seller,
            arbitrator: arbitrator,
            amount: amount,
            status: Status.Created,
            createdAt: block.timestamp
        });

        emit EscrowCreated(escrowId, msg.sender, seller, arbitrator, amount);
    }

    // ==========================================
    // DEPOSIT FUNDS
    // ==========================================

    function depositFunds(uint256 escrowId)
        external
        payable
        virtual
        nonReentrant
        escrowExists(escrowId)
        onlyBuyer(escrowId)
    {
        Escrow storage escrow = escrows[escrowId];

        if (escrow.status != Status.Created) {
            revert InvalidStatus();
        }

        if (msg.value != escrow.amount) {
            revert IncorrectDeposit();
        }

        escrow.status = Status.Funded;

        emit FundsDeposited(escrowId, msg.value);
    }

    // ==========================================
    // ACCEPT ESCROW
    // ==========================================

    function acceptEscrow(uint256 escrowId) external escrowExists(escrowId) onlySeller(escrowId) {
        Escrow storage escrow = escrows[escrowId];

        if (escrow.status != Status.Funded) {
            revert InvalidStatus();
        }

        escrow.status = Status.Accepted;

        emit EscrowAccepted(escrowId);
    }

    // ==========================================
    // RELEASE FUNDS
    // ==========================================

    function releaseFunds(uint256 escrowId) external nonReentrant escrowExists(escrowId) onlyBuyer(escrowId) {
        Escrow storage escrow = escrows[escrowId];

        if (escrow.status != Status.Accepted) {
            revert InvalidStatus();
        }

        _releaseFunds(escrowId);
    }

    // ==========================================
    // RAISE DISPUTE
    // ==========================================

    function raiseDispute(uint256 escrowId) external escrowExists(escrowId) {
        Escrow storage escrow = escrows[escrowId];

        if (msg.sender != escrow.buyer && msg.sender != escrow.seller) {
            revert NotParticipant();
        }

        if (escrow.status != Status.Accepted) {
            revert InvalidStatus();
        }

        escrow.status = Status.Disputed;

        emit DisputeRaised(escrowId, msg.sender);
    }

    // ==========================================
    // RESOLVE DISPUTE
    // ==========================================
    function resolveDispute(uint256 escrowId, bool sellerWins)
        external
        nonReentrant
        escrowExists(escrowId)
        onlyArbitrator(escrowId)
    {
        Escrow storage escrow = escrows[escrowId];

        if (escrow.status != Status.Disputed) {
            revert InvalidStatus();
        }

        emit DisputeResolved(escrowId, sellerWins);

        if (sellerWins) {
            _releaseFunds(escrowId);
        } else {
            _refundBuyer(escrowId);
        }
    }

    // ==========================================
    // REFUND BUYER
    // ==========================================

    function refundBuyer(uint256 escrowId) external nonReentrant escrowExists(escrowId) onlyBuyer(escrowId) {
        Escrow storage escrow = escrows[escrowId];

        if (escrow.status != Status.Funded) {
            revert InvalidStatus();
        }

        _refundBuyer(escrowId);
    }

    // ==========================================
    // INTERNAL PAYMENT FUNCTIONS
    // ==========================================
    function _releaseFunds(uint256 escrowId) internal virtual {
        Escrow storage escrow = escrows[escrowId];

        escrow.status = Status.Released;

        emit FundsReleased(escrowId, escrow.seller, escrow.amount);

        _transferETH(escrow.seller, escrow.amount);
    }

    function _refundBuyer(uint256 escrowId) internal virtual {
        Escrow storage escrow = escrows[escrowId];

        escrow.status = Status.Refunded;

        emit BuyerRefunded(escrowId, escrow.buyer, escrow.amount);

        _transferETH(escrow.buyer, escrow.amount);
    }

    function _transferETH(address recipient, uint256 amount) internal {
        (bool success,) = payable(recipient).call{value: amount}("");

        if (!success) {
            revert TransferFailed();
        }
    }

    // ==========================================
    // VIEW FUNCTIONS
    // ==========================================

    function getEscrow(uint256 escrowId) external view escrowExists(escrowId) returns (Escrow memory) {
        return escrows[escrowId];
    }

    function version() external pure virtual returns (uint256) {
        return 1;
    }

    // ==========================================
    // UUPS UPGRADE AUTHORIZATION
    // ==========================================

    function _authorizeUpgrade(address newImplementation) internal override onlyOwner {}
}

// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
import {Test} from "forge-std/Test.sol";
import {EscrowV1} from "../src/EscrowV1.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

contract CallbackBuyer {
    EscrowV1 immutable escrow;
    uint256 id;
    bool public blocked;

    constructor(EscrowV1 target) {
        escrow = target;
    }

    function run(address seller, address arb) external payable {
        id = escrow.createEscrow(seller, arb, msg.value);
        escrow.depositFunds{value: msg.value}(id);
        escrow.refundBuyer(id);
    }

    receive() external payable {
        try escrow.refundBuyer(id) {
            revert("second refund succeeded");
        } catch (bytes memory reason) {
            blocked = bytes4(reason) == bytes4(keccak256("ReentrancyGuardReentrantCall()"));
        }
    }
}

contract EscrowV1Test is Test {
    EscrowV1 e;
    EscrowV1 impl;
    address buyer = makeAddr("buyer");
    address seller = makeAddr("seller");
    address arb = makeAddr("arbitrator");
    address outsider = makeAddr("outsider");
    uint256 constant PRICE = 1 ether;

    function setUp() public {
        impl = new EscrowV1();
        e = EscrowV1(address(new ERC1967Proxy(address(impl), abi.encodeCall(EscrowV1.initialize, (address(this))))));
        vm.deal(buyer, 10 ether);
        vm.deal(outsider, 2 ether);
    }

    function create() internal returns (uint256) {
        vm.prank(buyer);
        return e.createEscrow(seller, arb, PRICE);
    }

    function fund() internal returns (uint256 id) {
        id = create();
        vm.prank(buyer);
        e.depositFunds{value: PRICE}(id);
    }

    function accept() internal returns (uint256 id) {
        id = fund();
        vm.prank(seller);
        e.acceptEscrow(id);
    }

    function dispute(address who) internal returns (uint256 id) {
        id = accept();
        vm.prank(who);
        e.raiseDispute(id);
    }

    function status(uint256 id, EscrowV1.Status expected) internal view {
        assertEq(uint256(e.getEscrow(id).status), uint256(expected));
    }

    function test_ProxyInitialization() public view {
        assertEq(e.version(), 1);
        assertEq(e.escrowCount(), 0);
        assertEq(impl.owner(), address(0));
    }

    function test_Owner() public view {
        assertEq(e.owner(), address(this));
    }

    function test_NoReinitialization() public {
        vm.expectRevert(bytes4(keccak256("InvalidInitialization()")));
        e.initialize(outsider);
    }

    function test_ImplementationLocked() public {
        vm.expectRevert(bytes4(keccak256("InvalidInitialization()")));
        impl.initialize(outsider);
    }

    function test_Create() public {
        uint256 id = create();
        EscrowV1.Escrow memory a = e.getEscrow(id);
        assertEq(id, 1);
        assertEq(a.buyer, buyer);
        assertEq(a.seller, seller);
        assertEq(a.arbitrator, arb);
        assertEq(a.amount, PRICE);
        status(id, EscrowV1.Status.Created);
    }

    function test_ZeroAmount() public {
        vm.expectRevert(EscrowV1.InvalidAmount.selector);
        e.createEscrow(seller, arb, 0);
    }

    function test_InvalidAddress() public {
        vm.expectRevert(EscrowV1.InvalidAddress.selector);
        e.createEscrow(address(0), arb, PRICE);
    }

    function test_DuplicateParticipants() public {
        vm.expectRevert(EscrowV1.InvalidParticipants.selector);
        e.createEscrow(seller, seller, PRICE);
    }

    function test_Deposit() public {
        uint256 id = fund();
        status(id, EscrowV1.Status.Funded);
        assertEq(address(e).balance, PRICE);
        assertEq(address(impl).balance, 0);
    }

    function test_WrongDeposit() public {
        uint256 id = create();
        vm.expectRevert(EscrowV1.IncorrectDeposit.selector);
        vm.prank(buyer);
        e.depositFunds{value: PRICE - 1}(id);
    }

    function test_UnauthorizedDeposit() public {
        uint256 id = create();
        vm.expectRevert(EscrowV1.NotBuyer.selector);
        vm.prank(outsider);
        e.depositFunds{value: PRICE}(id);
    }

    function test_Accept() public {
        uint256 id = accept();
        status(id, EscrowV1.Status.Accepted);
    }

    function test_UnauthorizedAcceptance() public {
        uint256 id = fund();
        vm.expectRevert(EscrowV1.NotSeller.selector);
        vm.prank(buyer);
        e.acceptEscrow(id);
    }

    function test_Release() public {
        uint256 id = accept();
        vm.prank(buyer);
        e.releaseFunds(id);
        assertEq(seller.balance, PRICE);
        assertEq(address(e).balance, 0);
        status(id, EscrowV1.Status.Released);
    }

    function test_NoDoubleRelease() public {
        uint256 id = accept();
        vm.prank(buyer);
        e.releaseFunds(id);
        vm.expectRevert(EscrowV1.InvalidStatus.selector);
        vm.prank(buyer);
        e.releaseFunds(id);
    }

    function test_RefundBeforeAcceptance() public {
        uint256 id = fund();
        vm.prank(buyer);
        e.refundBuyer(id);
        assertEq(buyer.balance, 10 ether);
        status(id, EscrowV1.Status.Refunded);
    }

    function test_NoRefundAfterAcceptance() public {
        uint256 id = accept();
        vm.expectRevert(EscrowV1.InvalidStatus.selector);
        vm.prank(buyer);
        e.refundBuyer(id);
    }

    function test_BuyerDispute() public {
        uint256 id = dispute(buyer);
        status(id, EscrowV1.Status.Disputed);
    }

    function test_SellerDispute() public {
        uint256 id = dispute(seller);
        status(id, EscrowV1.Status.Disputed);
    }

    function test_UnauthorizedDispute() public {
        uint256 id = accept();
        vm.expectRevert(EscrowV1.NotParticipant.selector);
        vm.prank(outsider);
        e.raiseDispute(id);
    }

    function test_SellerWins() public {
        uint256 id = dispute(buyer);
        vm.prank(arb);
        e.resolveDispute(id, true);
        assertEq(seller.balance, PRICE);
        status(id, EscrowV1.Status.Released);
    }

    function test_BuyerWins() public {
        uint256 id = dispute(seller);
        vm.prank(arb);
        e.resolveDispute(id, false);
        assertEq(buyer.balance, 10 ether);
        status(id, EscrowV1.Status.Refunded);
    }

    function test_UnauthorizedResolution() public {
        uint256 id = dispute(buyer);
        vm.expectRevert(EscrowV1.NotArbitrator.selector);
        vm.prank(seller);
        e.resolveDispute(id, true);
    }

    function test_IndependentEscrows() public {
        uint256 first = accept();
        uint256 second = fund();
        vm.prank(buyer);
        e.releaseFunds(first);
        assertEq(address(e).balance, PRICE);
        status(second, EscrowV1.Status.Funded);
    }

    function test_ReentrantRefundBlocked() public {
        fund(); // Keep another buyer's funds available during the callback.
        CallbackBuyer callback = new CallbackBuyer(e);
        vm.deal(address(this), PRICE);
        callback.run{value: PRICE}(seller, arb);
        assertTrue(callback.blocked());
        assertEq(address(callback).balance, PRICE);
        assertEq(address(e).balance, PRICE);
    }

    function test_TransferFailureRollsBack() public {
        vm.prank(buyer);
        uint256 id = e.createEscrow(address(this), arb, PRICE);
        vm.prank(buyer);
        e.depositFunds{value: PRICE}(id);
        e.acceptEscrow(id);
        vm.expectRevert(EscrowV1.TransferFailed.selector);
        vm.prank(buyer);
        e.releaseFunds(id);
        status(id, EscrowV1.Status.Accepted);
        assertEq(address(e).balance, PRICE);
    }

    receive() external payable {
        revert("reject ETH");
    }
}

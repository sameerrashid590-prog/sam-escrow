// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {EscrowV1} from "../src/EscrowV1.sol";
import {EscrowV2} from "../src/EscrowV2.sol";

contract EscrowUpgradeTest is Test {
    EscrowV1 e;
    address buyer = makeAddr("buyer");
    address seller = makeAddr("seller");
    address arb = makeAddr("arb");
    uint256 constant PRICE = 1 ether;

    function setUp() public {
        e = EscrowV1(
            address(new ERC1967Proxy(address(new EscrowV1()), abi.encodeCall(EscrowV1.initialize, (address(this)))))
        );
        vm.deal(buyer, 10 ether);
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

    function test_OnlyOwnerCanUpgrade() public {
        EscrowV2 implementation = new EscrowV2();
        vm.prank(buyer);
        vm.expectRevert(abi.encodeWithSignature("OwnableUnauthorizedAccount(address)", buyer));
        e.upgradeToAndCall(address(implementation), "");
        assertEq(e.version(), 1);
    }

    function test_UpgradePreservesAllV1States() public {
        uint256 released = accept();
        vm.prank(buyer);
        e.releaseFunds(released);
        uint256 refunded = fund();
        vm.prank(buyer);
        e.refundBuyer(refunded);
        uint256 open = accept();
        vm.prank(seller);
        e.raiseDispute(open);
        uint256 pending = create();
        uint256 funded = fund();
        uint256 accepted = accept();

        bytes32[6] memory records;
        for (uint256 i = 0; i < 6; i++) {
            records[i] = keccak256(abi.encode(e.getEscrow(i + 1)));
        }

        EscrowV2 implementation = new EscrowV2();

        e.upgradeToAndCall(address(implementation), "");
        assertEq(e.owner(), address(this));
        assertEq(e.version(), 2);
        assertEq(e.escrowCount(), 6);
        assertEq(address(e).balance, 3 ether);
        for (uint256 i = 0; i < 6; i++) {
            assertEq(keccak256(abi.encode(e.getEscrow(i + 1))), records[i]);
        }

        vm.prank(arb);
        e.resolveDispute(open, true);
        vm.startPrank(buyer);
        e.releaseFunds(accepted);
        e.refundBuyer(funded);
        e.depositFunds{value: PRICE}(pending);
        e.refundBuyer(pending);
        assertEq(e.createEscrow(seller, arb, PRICE), 7);
        vm.stopPrank();
        assertEq(seller.balance, 3 ether);
        assertEq(address(e).balance, 0);
        assertEq(EscrowV2(address(e)).feeRecipient(7), address(this));
    }
}

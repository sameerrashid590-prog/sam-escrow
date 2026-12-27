// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {EscrowV1} from "../src/EscrowV1.sol";
import {EscrowV2} from "../src/EscrowV2.sol";
import {MockUSDC} from "./mocks/MockUSDC.sol";

contract EscrowV2Test is Test {
    EscrowV2 e;
    MockUSDC usdc;
    address buyer = makeAddr("buyer");
    address seller = makeAddr("seller");
    address arb = makeAddr("arb");
    address platform = makeAddr("platform");

    function setUp() public {
        e = EscrowV2(
            address(new ERC1967Proxy(address(new EscrowV2()), abi.encodeCall(EscrowV1.initialize, (platform))))
        );
        vm.chainId(11155111);
        vm.etch(e.USDC(), address(new MockUSDC(buyer)).code);
        usdc = MockUSDC(e.USDC());
        deal(address(usdc), buyer, 100e6, true);
        vm.deal(buyer, 2 ether);
    }

    function fundUSDC() internal returns (uint256 id) {
        vm.startPrank(buyer);
        id = e.createUSDCEscrow(seller, arb, 10e6);
        usdc.approve(address(e), 10e6);
        e.depositFunds(id);
        vm.stopPrank();
    }

    function test_ETHAndUSDCRemainSeparate() public {
        uint256 tokenId = fundUSDC();
        vm.startPrank(buyer);
        uint256 id = e.createEscrow(seller, arb, 1 ether);
        e.depositFunds{value: 1 ether}(id);
        vm.stopPrank();
        vm.prank(seller);
        e.acceptEscrow(id);
        vm.prank(buyer);
        e.releaseFunds(id);
        assertEq(seller.balance, 0.99 ether);
        assertEq(platform.balance, 0.01 ether);
        assertEq(usdc.balanceOf(address(e)), 10e6);
        vm.prank(buyer);
        e.refundBuyer(tokenId);
        assertEq(usdc.balanceOf(buyer), 100e6);
        assertEq(usdc.balanceOf(platform), 0);
    }

    function test_TokenReleaseOnce() public {
        uint256 id = fundUSDC();
        vm.prank(seller);
        e.acceptEscrow(id);
        vm.startPrank(buyer);
        e.releaseFunds(id);
        vm.expectRevert(EscrowV1.InvalidStatus.selector);
        e.releaseFunds(id);
        vm.stopPrank();
        assertEq(usdc.balanceOf(seller), 9_900_000);
        assertEq(usdc.balanceOf(platform), 100_000);
        assertEq(usdc.balanceOf(address(e)), 0);
    }

    function testFuzz_Dispute(bool sellerWins) public {
        uint256 id = fundUSDC();
        vm.startPrank(seller);
        e.acceptEscrow(id);
        e.raiseDispute(id);
        vm.stopPrank();
        vm.prank(arb);
        e.resolveDispute(id, sellerWins);
        assertEq(usdc.balanceOf(buyer), sellerWins ? 90e6 : 100e6);
        assertEq(usdc.balanceOf(seller), sellerWins ? 9_900_000 : 0);
        assertEq(usdc.balanceOf(platform), sellerWins ? 100_000 : 0);
        assertEq(usdc.balanceOf(address(e)), 0);
    }

    function test_TokenNeedsApprovalAndRejectsETH() public {
        vm.startPrank(buyer);
        uint256 id = e.createUSDCEscrow(seller, arb, 10e6);
        vm.expectRevert(EscrowV1.IncorrectDeposit.selector);
        e.depositFunds{value: 1}(id);
        vm.expectRevert();
        e.depositFunds(id);
        vm.stopPrank();
        assertEq(uint256(e.getEscrow(id).status), uint256(EscrowV1.Status.Created));
    }

    function test_WrongChain() public {
        vm.chainId(1);
        vm.expectRevert(EscrowV1.InvalidAddress.selector);
        e.createUSDCEscrow(seller, arb, 10e6);
    }
}

// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Script} from "forge-std/Script.sol";
import {EscrowV1} from "../src/EscrowV1.sol";
import {EscrowV2} from "../src/EscrowV2.sol";

contract UpgradeEscrow is Script {
    function run() external {
        uint256 key = vm.envUint("PRIVATE_KEY");
        EscrowV1 proxy = EscrowV1(vm.envAddress("PROXY"));
        require(block.chainid == 11155111, "Sepolia only");
        require(proxy.owner() == vm.addr(key), "Wrong owner");
        require(proxy.version() == 1, "Expected V1");
        uint256 count = proxy.escrowCount();

        vm.startBroadcast(key);
        EscrowV2 implementation = new EscrowV2();
        proxy.upgradeToAndCall(address(implementation), "");
        vm.stopBroadcast();

        require(proxy.version() == 2 && proxy.escrowCount() == count, "Upgrade check failed");
    }
}

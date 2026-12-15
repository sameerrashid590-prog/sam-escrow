// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Script, console} from "forge-std/Script.sol";

import {EscrowV1} from "../src/EscrowV1.sol";

import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

contract DeployEscrow is Script {
    function run() external returns (EscrowV1 implementation, ERC1967Proxy proxy) {
        uint256 privateKey = vm.envUint("PRIVATE_KEY");

        address owner = vm.addr(privateKey);

        require(owner == vm.envAddress("DEPLOYER_ADDRESS"), "Private key and deployer address mismatch");

        vm.startBroadcast(privateKey);
        // Step 1: Deploy implementation
        implementation = new EscrowV1();

        // Step 2: Encode initializer
        bytes memory initData = abi.encodeCall(EscrowV1.initialize, (owner));

        // Step 3: Deploy and initialize proxy
        proxy = new ERC1967Proxy(address(implementation), initData);

        vm.stopBroadcast();

        // Step 4: Interact through proxy
        EscrowV1 escrow = EscrowV1(address(proxy));

        // Step 5: Verify initialization
        require(escrow.owner() == owner, "Incorrect owner");

        require(escrow.version() == 1, "Incorrect version");

        // Step 6: Print deployment details
        console.log("---------------------------");

        console.log("Implementation:", address(implementation));

        console.log("Proxy:", address(proxy));

        console.log("Owner:", escrow.owner());

        console.log("Version:", escrow.version());

        console.log("Escrow Count:", escrow.escrowCount());

        console.log("---------------------------");
    }
}

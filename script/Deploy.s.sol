// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {MetaTransferForwarder} from "../src/MetaTransferForwarder.sol";
import {MockUSDC} from "../src/mocks/MockUSDC.sol";
import {MockDAI} from "../src/mocks/MockDAI.sol";

/// @title Deploy
/// @notice Deploys all contracts and mints test tokens
contract Deploy is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envOr("PRIVATE_KEY", uint256(0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80)); // Default Anvil key

        vm.startBroadcast(deployerPrivateKey);

        // Deploy contracts
        uint256 relayerFeeBps = 10; // 0.1%
        MetaTransferForwarder forwarder = new MetaTransferForwarder(relayerFeeBps);
        MockUSDC usdc = new MockUSDC();
        MockDAI dai = new MockDAI();

        console2.log("MetaTransferForwarder deployed at:", address(forwarder));
        console2.log("MockUSDC deployed at:", address(usdc));
        console2.log("MockDAI deployed at:", address(dai));

        // Mint tokens to Anvil default accounts
        address[10] memory anvilAccounts = [
            0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266, // Account 0
            0x70997970C51812dc3A010C7d01b50e0d17dc79C8, // Account 1
            0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC, // Account 2
            0x90F79bf6EB2c4f870365E785982E1f101E93b906, // Account 3
            0x15d34AAf54267DB7D7c367839AAf71A00a2C6A65, // Account 4
            0x9965507D1a55bcC2695C58ba16FB37d819B0A4dc, // Account 5
            0x976EA74026E726554dB657fA54763abd0C3a0aa9, // Account 6
            0x14dC79964da2C08b23698B3D3cc7Ca32193d9955, // Account 7
            0x23618e81E3f5cdF7f54C3d65f7FBc0aBf5B21E8f, // Account 8
            0xa0Ee7A142d267C1f36714E4a8F75612F20a79720  // Account 9
        ];

        uint256 mintAmount = 10_000e6; // 10,000 USDC
        uint256 mintAmountDAI = 10_000e18; // 10,000 DAI

        for (uint256 i = 0; i < anvilAccounts.length; i++) {
            usdc.mint(anvilAccounts[i], mintAmount);
            dai.mint(anvilAccounts[i], mintAmountDAI);
        }

        console2.log("Minted", mintAmount / 1e6, "USDC to each account");
        console2.log("Minted", mintAmountDAI / 1e18, "DAI to each account");

        vm.stopBroadcast();

        // Write deployment addresses to file
        string memory output = string.concat(
            '{\n',
            '  "MetaTransferForwarder": "', vm.toString(address(forwarder)), '",\n',
            '  "MockUSDC": "', vm.toString(address(usdc)), '",\n',
            '  "MockDAI": "', vm.toString(address(dai)), '",\n',
            '  "chainId": ', vm.toString(block.chainid), '\n',
            '}\n'
        );

        vm.writeFile("./deployments.json", output);
        console2.log("\nDeployment addresses written to deployments.json");
    }
}

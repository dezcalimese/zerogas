# Gasless Stablecoin Transfers

**Smart contracts enabling gasless ERC20 token transfers using EIP-712 signatures and meta-transactions.**

⚠️ **NOT AUDITED**: These contracts have not undergone a professional security audit. Use at your own risk. Recommended for educational purposes and testnets only.

## Overview

This project implements a meta-transaction forwarder that allows users to transfer ERC20 tokens without paying gas fees. The sender signs an off-chain message (EIP-712), and a relayer submits the transaction on-chain, paying the gas fees on behalf of the user.

### Key Features

- ✅ **Gasless Transfers**: Users never pay gas - relayers handle all transaction costs
- ✅ **EIP-712 Signatures**: Type-safe, structured data signing with domain separation
- ✅ **Replay Attack Protection**: Per-user nonce tracking prevents signature reuse
- ✅ **Batch Transfers**: Execute multiple transfers in a single transaction
- ✅ **Relayer Incentives**: Configurable fee mechanism (0-1%) to compensate relayers
- ✅ **EIP-2612 Permit Support**: Compatible with permit-enabled tokens like USDC and DAI
- ✅ **Security Hardened**: Reentrancy guards, signature malleability protection, deadline enforcement
- ✅ **Gas Optimized**: Compiled with `via-ir` for optimal bytecode
- ✅ **Comprehensive Tests**: 13 test cases with 100% passing rate including fuzzing

## Architecture

```
┌─────────────┐                    ┌──────────────────┐
│    User     │                    │     Relayer      │
└──────┬──────┘                    └────────┬─────────┘
       │                                    │
       │ 1. Sign EIP-712 Message           │
       │    (off-chain, no gas)             │
       ├───────────────────────────────────>│
       │                                    │
       │                                    │ 2. Submit Transaction
       │                                    │    (relayer pays gas)
       │                                    ▼
       │                         ┌──────────────────────┐
       │                         │ MetaTransferForwarder │
       │                         │  - Verify signature   │
       │                         │  - Check nonce        │
       │                         │  - Execute transfer   │
       │                         │  - Pay relayer fee    │
       │                         └──────────┬───────────┘
       │                                    │
       │ 3. Tokens Transferred              │
       │    (minus small fee)                │
       │<───────────────────────────────────┘
       │
```

### How It Works

1. **User Signs Message**: The user creates an EIP-712 typed data signature containing:
   - Sender address (`from`)
   - Recipient address (`to`)
   - Token address (`token`)
   - Amount to transfer (`amount`)
   - Current nonce (`nonce`)
   - Expiration timestamp (`deadline`)

2. **Relayer Submits**: A relayer (anyone willing to pay gas) calls `executeMetaTransfer()` with the signature and transfer details

3. **Contract Verifies**: The `MetaTransferForwarder` contract:
   - Validates the signature matches the sender
   - Checks the deadline hasn't expired
   - Verifies and increments the nonce
   - Protects against signature malleability

4. **Transfer Executes**: The contract calls `transferFrom()` on the ERC20 token:
   - Sends amount minus fee to recipient
   - Sends small fee to relayer as compensation

## Technical Details

### EIP-712 Structured Data

The contract uses EIP-712 for type-safe, human-readable signatures:

```solidity
struct MetaTransfer {
    address from;
    address to;
    address token;
    uint256 amount;
    uint256 nonce;
    uint256 deadline;
}
```

**Domain Separator:**
- Name: `"MetaTransferForwarder"`
- Version: `"1"`
- ChainId: Network-specific (prevents cross-chain replays)
- Verifying Contract: Contract address

### Security Features

1. **Replay Attack Prevention**
   - Per-user nonce tracking (`mapping(address => uint256) public nonces`)
   - Nonce increments after each successful transfer
   - Old signatures become invalid after use

2. **Signature Malleability Protection**
   - Validates `s` value is in lower half order
   - Rejects malleable signatures that could be replayed

3. **Deadline Enforcement**
   - All signatures include expiration timestamp
   - Prevents indefinite signature validity

4. **Reentrancy Guards**
   - OpenZeppelin's `ReentrancyGuard` on all state-changing functions
   - Prevents reentrancy attacks during token transfers

5. **Access Controls**
   - Owner-only functions for fee updates
   - Fee capped at 1% (100 basis points)

### Gas Analysis

Based on test results with USDC transfers:

| Transfer Type | Gas Cost | Who Pays | Notes |
|--------------|----------|----------|-------|
| Standard `transfer()` | ~36,905 | User | User pays gas in ETH |
| **Meta Transfer** | ~90,603 | **Relayer** | **User pays 0 gas** |
| Gas Overhead | +53,698 | Relayer | Cost of signature verification |

**Key Insight**: While meta-transfers use more gas (~2.5x), the **user pays nothing**. This is ideal for:
- User onboarding (no ETH needed)
- Stablecoin-only users
- Improving UX in dApps
- Abstracting gas complexity

## Smart Contracts

### MetaTransferForwarder.sol

Main contract implementing the meta-transaction logic.

**Key Functions:**

```solidity
function executeMetaTransfer(
    address from,
    address to,
    address token,
    uint256 amount,
    uint256 deadline,
    bytes calldata signature
) external nonReentrant
```

Executes a single meta-transfer after validating the EIP-712 signature.

```solidity
function executeBatchMetaTransfer(
    address from,
    address token,
    address[] calldata recipients,
    uint256[] calldata amounts,
    uint256 deadline,
    bytes calldata signature
) external nonReentrant
```

Executes multiple transfers in one transaction for gas efficiency.

```solidity
function setRelayerFee(uint256 newFeeBps) external
```

Updates the relayer fee (owner only, max 100 bps = 1%).

### Mock Tokens

- **MockUSDC.sol**: 6-decimal USDC mock with EIP-2612 permit
- **MockDAI.sol**: 18-decimal DAI mock with EIP-2612 permit

Both include `mint()` functions for easy testing.

## Installation

### Prerequisites

- [Foundry](https://book.getfoundry.sh/getting-started/installation)
- [Git](https://git-scm.com/)

### Setup

```bash
# Clone the repository
git clone <your-repo-url>
cd gasless-stablecoin-transfers

# Install dependencies (Foundry handles this automatically)
forge install

# Build contracts
forge build
```

## Usage

### Running Tests

```bash
# Run all tests with verbose output
forge test -vvv

# Run tests with gas reporting
forge test --gas-report

# Run specific test
forge test --match-test testValidMetaTransfer -vvv

# Run fuzz tests with more runs
forge test --fuzz-runs 10000
```

### Deployment

#### Local (Anvil)

```bash
# Terminal 1: Start local Ethereum node
anvil

# Terminal 2: Deploy contracts
npm run deploy:local
# or
forge script script/Deploy.s.sol:Deploy --rpc-url http://localhost:8545 --broadcast
```

This will:
- Deploy `MetaTransferForwarder` with 0.1% relayer fee
- Deploy `MockUSDC` and `MockDAI`
- Mint 10,000 tokens to all 10 Anvil accounts
- Output deployment addresses to `deployments.json`

#### Testnet / Mainnet

```bash
# Set environment variables
export PRIVATE_KEY=<your-private-key>
export RPC_URL=<your-rpc-url>
export ETHERSCAN_API_KEY=<your-api-key> # for verification

# Deploy and verify
npm run deploy:testnet
```

### Integration Example

```javascript
// Using viem.js and EIP-712

import { createWalletClient, http } from 'viem';
import { privateKeyToAccount } from 'viem/accounts';
import { mainnet } from 'viem/chains';

const account = privateKeyToAccount('0x...');
const client = createWalletClient({
  account,
  chain: mainnet,
  transport: http()
});

// 1. Get current nonce
const nonce = await publicClient.readContract({
  address: forwarderAddress,
  abi: forwarderABI,
  functionName: 'nonces',
  args: [account.address]
});

// 2. Sign EIP-712 message
const signature = await account.signTypedData({
  domain: {
    name: 'MetaTransferForwarder',
    version: '1',
    chainId: 1,
    verifyingContract: forwarderAddress
  },
  types: {
    MetaTransfer: [
      { name: 'from', type: 'address' },
      { name: 'to', type: 'address' },
      { name: 'token', type: 'address' },
      { name: 'amount', type: 'uint256' },
      { name: 'nonce', type: 'uint256' },
      { name: 'deadline', type: 'uint256' }
    ]
  },
  primaryType: 'MetaTransfer',
  message: {
    from: account.address,
    to: recipientAddress,
    token: usdcAddress,
    amount: 100000000n, // 100 USDC (6 decimals)
    nonce,
    deadline: BigInt(Math.floor(Date.now() / 1000) + 3600) // 1 hour
  }
});

// 3. Send signature to relayer (via API, webhook, etc.)
// Relayer then calls executeMetaTransfer() on-chain
```

## Test Coverage

All 13 tests pass with comprehensive coverage:

| Test | Purpose |
|------|---------|
| `testValidMetaTransfer` | Happy path execution |
| `testReplayAttackPrevention` | Nonce prevents signature reuse |
| `testExpiredSignature` | Deadline enforcement |
| `testInvalidSignature` | Signature validation |
| `testBatchMetaTransfer` | Batch transfer functionality |
| `testBatchArrayLengthMismatch` | Input validation |
| `testGasComparison` | Gas cost analysis |
| `testWithDAI` | 18-decimal token support |
| `testSetRelayerFee` | Fee update mechanism |
| `testSetRelayerFeeOnlyOwner` | Access control |
| `testSetRelayerFeeInvalidFee` | Fee bounds checking |
| `testZeroRelayerFee` | Zero-fee operation |
| `testFuzzMetaTransfer` | Fuzzing with 256 runs |

```bash
Ran 13 tests for test/MetaTransferForwarder.t.sol:MetaTransferForwarderTest
Suite result: ok. 13 passed; 0 failed; 0 skipped
```

## Project Structure

```
├── src/
│   ├── MetaTransferForwarder.sol    # Main meta-transaction contract
│   └── mocks/
│       ├── MockUSDC.sol             # 6-decimal USDC mock
│       └── MockDAI.sol              # 18-decimal DAI mock
├── test/
│   └── MetaTransferForwarder.t.sol  # Comprehensive test suite
├── script/
│   └── Deploy.s.sol                 # Deployment script
├── foundry.toml                     # Foundry configuration
├── package.json                     # NPM scripts
└── README.md                        # This file
```

## Security Considerations

### Known Limitations

1. **Relayer Dependency**: System requires active relayers willing to pay gas
2. **Fee Mechanism**: Current implementation uses percentage-based fees; consider fixed fees for small transfers
3. **EIP-2612 Support**: Not all ERC20 tokens support permit; requires pre-approval for non-permit tokens
4. **Centralization**: Contract owner can update fees; consider governance or immutability

### Best Practices

- Always use latest Solidity version with known bug fixes
- Implement rate limiting in relayer infrastructure
- Monitor for abnormal activity (nonce jumps, failed transactions)
- Use hardware wallets for deployer keys
- Implement emergency pause mechanism for production

## Gas Optimization

The contracts are optimized for gas efficiency:

- ✅ Custom errors instead of revert strings
- ✅ `via-ir` compilation for better optimizer
- ✅ Unchecked arithmetic where safe
- ✅ Efficient storage packing
- ✅ Minimal external calls

## License

MIT License - see LICENSE file for details

## Contributing

Contributions are welcome! Please:

1. Fork the repository
2. Create a feature branch
3. Add tests for new functionality
4. Ensure all tests pass (`forge test`)
5. Submit a pull request

## Resources

- [EIP-712: Typed structured data hashing and signing](https://eips.ethereum.org/EIPS/eip-712)
- [EIP-2612: Permit Extension for ERC20](https://eips.ethereum.org/EIPS/eip-2612)
- [Foundry Book](https://book.getfoundry.sh/)
- [OpenZeppelin Contracts](https://docs.openzeppelin.com/contracts/)

## Support

For questions or issues, please open an issue on GitHub.

---

**Built with ❤️ using Foundry, Solidity 0.8.24, and modern Web3 standards**

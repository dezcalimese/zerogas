// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title MetaTransferForwarder
/// @notice Enables gasless ERC20 token transfers using EIP-712 signatures
/// @dev Implements EIP-712 for structured data signing and prevents replay attacks with nonces
contract MetaTransferForwarder is ReentrancyGuard {
    /// @notice EIP-712 domain separator
    bytes32 private immutable DOMAIN_SEPARATOR;

    /// @notice EIP-712 typehash for MetaTransfer struct
    bytes32 public constant META_TRANSFER_TYPEHASH =
        keccak256(
            "MetaTransfer(address from,address to,address token,uint256 amount,uint256 nonce,uint256 deadline)"
        );

    /// @notice EIP-712 typehash for BatchMetaTransfer struct
    bytes32 public constant BATCH_META_TRANSFER_TYPEHASH =
        keccak256(
            "BatchMetaTransfer(address from,address token,address[] recipients,uint256[] amounts,uint256 nonce,uint256 deadline)"
        );

    /// @notice Nonce for each user to prevent replay attacks
    mapping(address => uint256) public nonces;

    /// @notice Fee charged to sender for gas compensation (in basis points, e.g., 10 = 0.1%)
    uint256 public relayerFeeBps;

    /// @notice Contract owner
    address public owner;

    /// @notice Emitted when a meta-transfer is executed
    event MetaTransferExecuted(
        address indexed from,
        address indexed to,
        address indexed token,
        uint256 amount,
        uint256 nonce,
        address relayer
    );

    /// @notice Emitted when a batch meta-transfer is executed
    event BatchMetaTransferExecuted(
        address indexed from,
        address indexed token,
        uint256 totalAmount,
        uint256 nonce,
        address relayer
    );

    /// @notice Emitted when the relayer fee is updated
    event RelayerFeeUpdated(uint256 oldFee, uint256 newFee);

    /// @notice Invalid signature
    error InvalidSignature();

    /// @notice Signature has expired
    error SignatureExpired();

    /// @notice Invalid nonce
    error InvalidNonce();

    /// @notice Array length mismatch
    error ArrayLengthMismatch();

    /// @notice Invalid fee (must be <= 100 bps = 1%)
    error InvalidFee();

    /// @notice Only owner can call
    error OnlyOwner();

    /// @notice Transfer failed
    error TransferFailed();

    /// @param _relayerFeeBps Initial relayer fee in basis points (max 100 = 1%)
    constructor(uint256 _relayerFeeBps) {
        if (_relayerFeeBps > 100) revert InvalidFee();

        owner = msg.sender;
        relayerFeeBps = _relayerFeeBps;

        // Construct EIP-712 domain separator
        DOMAIN_SEPARATOR = keccak256(
            abi.encode(
                keccak256(
                    "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"
                ),
                keccak256(bytes("MetaTransferForwarder")),
                keccak256(bytes("1")),
                block.chainid,
                address(this)
            )
        );
    }

    /// @notice Execute a meta-transfer on behalf of a user
    /// @param from The address sending tokens
    /// @param to The address receiving tokens
    /// @param token The ERC20 token address
    /// @param amount The amount to transfer
    /// @param deadline Signature expiration timestamp
    /// @param signature The EIP-712 signature
    function executeMetaTransfer(
        address from,
        address to,
        address token,
        uint256 amount,
        uint256 deadline,
        bytes calldata signature
    ) external nonReentrant {
        // Check deadline
        if (block.timestamp > deadline) revert SignatureExpired();

        // Get and increment nonce
        uint256 nonce = nonces[from]++;

        // Verify signature
        bytes32 structHash = keccak256(
            abi.encode(META_TRANSFER_TYPEHASH, from, to, token, amount, nonce, deadline)
        );
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", DOMAIN_SEPARATOR, structHash));

        address signer = _recoverSigner(digest, signature);
        if (signer != from || signer == address(0)) revert InvalidSignature();

        // Calculate relayer fee
        uint256 relayerFee = (amount * relayerFeeBps) / 10000;
        uint256 amountAfterFee = amount - relayerFee;

        // Execute transfer
        bool success = IERC20(token).transferFrom(from, to, amountAfterFee);
        if (!success) revert TransferFailed();

        // Transfer relayer fee if applicable
        if (relayerFee > 0) {
            success = IERC20(token).transferFrom(from, msg.sender, relayerFee);
            if (!success) revert TransferFailed();
        }

        emit MetaTransferExecuted(from, to, token, amount, nonce, msg.sender);
    }

    /// @notice Execute a batch meta-transfer on behalf of a user
    /// @param from The address sending tokens
    /// @param token The ERC20 token address
    /// @param recipients Array of recipient addresses
    /// @param amounts Array of amounts to transfer
    /// @param deadline Signature expiration timestamp
    /// @param signature The EIP-712 signature
    function executeBatchMetaTransfer(
        address from,
        address token,
        address[] calldata recipients,
        uint256[] calldata amounts,
        uint256 deadline,
        bytes calldata signature
    ) external nonReentrant {
        // Check deadline
        if (block.timestamp > deadline) revert SignatureExpired();

        // Check array lengths match
        if (recipients.length != amounts.length) revert ArrayLengthMismatch();

        // Get and increment nonce
        uint256 nonce = nonces[from]++;

        // Verify signature
        bytes32 structHash = keccak256(
            abi.encode(
                BATCH_META_TRANSFER_TYPEHASH,
                from,
                token,
                keccak256(abi.encodePacked(recipients)),
                keccak256(abi.encodePacked(amounts)),
                nonce,
                deadline
            )
        );
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", DOMAIN_SEPARATOR, structHash));

        address signer = _recoverSigner(digest, signature);
        if (signer != from || signer == address(0)) revert InvalidSignature();

        // Execute batch transfers
        uint256 totalAmount = 0;
        for (uint256 i = 0; i < recipients.length; i++) {
            uint256 amount = amounts[i];
            totalAmount += amount;

            // Calculate relayer fee for each transfer
            uint256 relayerFee = (amount * relayerFeeBps) / 10000;
            uint256 amountAfterFee = amount - relayerFee;

            // Execute transfer
            bool success = IERC20(token).transferFrom(from, recipients[i], amountAfterFee);
            if (!success) revert TransferFailed();

            // Transfer relayer fee if applicable
            if (relayerFee > 0) {
                success = IERC20(token).transferFrom(from, msg.sender, relayerFee);
                if (!success) revert TransferFailed();
            }
        }

        emit BatchMetaTransferExecuted(from, token, totalAmount, nonce, msg.sender);
    }

    /// @notice Update the relayer fee
    /// @param newFeeBps New fee in basis points (max 100 = 1%)
    function setRelayerFee(uint256 newFeeBps) external {
        if (msg.sender != owner) revert OnlyOwner();
        if (newFeeBps > 100) revert InvalidFee();

        uint256 oldFee = relayerFeeBps;
        relayerFeeBps = newFeeBps;

        emit RelayerFeeUpdated(oldFee, newFeeBps);
    }

    /// @notice Get the domain separator for this contract
    /// @return The EIP-712 domain separator
    function getDomainSeparator() external view returns (bytes32) {
        return DOMAIN_SEPARATOR;
    }

    /// @notice Recover signer address from signature
    /// @param digest The message digest
    /// @param signature The signature bytes
    /// @return The recovered signer address
    function _recoverSigner(
        bytes32 digest,
        bytes calldata signature
    ) private pure returns (address) {
        require(signature.length == 65, "Invalid signature length");

        bytes32 r;
        bytes32 s;
        uint8 v;

        assembly {
            r := calldataload(signature.offset)
            s := calldataload(add(signature.offset, 32))
            v := byte(0, calldataload(add(signature.offset, 64)))
        }

        // EIP-2 still allows signature malleability for ecrecover()
        // Remove this possibility by requiring the s value to be in the lower half order
        if (uint256(s) > 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0) {
            return address(0);
        }

        if (v != 27 && v != 28) {
            return address(0);
        }

        return ecrecover(digest, v, r, s);
    }
}

# Upgradeable escrow for ETH and USDC

A buyer locks funds in an escrow, a seller accepts the agreement, and an arbitrator settles disputes. I built the first version for ETH, then upgraded the same proxy on Ethereum Sepolia to support USDC and a 1% fee on seller payouts.

**Assignment 22 · Muhammad Sameer · Solidity 0.8.39 · Foundry · OpenZeppelin UUPS**

[Sepolia proxy](https://sepolia.etherscan.io/address/0xBd843A025aFeeabf310Aba5C18d94aAd663d6b6B) · [Upgrade transaction](https://sepolia.etherscan.io/tx/0xb57af332ee6956cde1a6a955dc3fb68efa62e9fdf8fea482a233768a2a90431f) · [USDC payout](https://sepolia.etherscan.io/tx/0xb855d471cb1fe1884e87f37d624ad61d4004eed6e1081360cbb67bdf183ad6b7) · [Test run](https://github.com/sameerrashid590-prog/sam-escrow/actions/runs/52137610200)

## Sepolia results

The first three agreements used ETH. I compared every field in their `getEscrow` records before and after the upgrade at block **12,424,257**. All three records matched. The next agreement used USDC through the same proxy.

| ID | Version | Deposit | Outcome |
| --- | --- | ---: | --- |
| 1 | V1 | 0.01 ETH | Buyer [created the agreement](https://sepolia.etherscan.io/tx/0x4bf37ee0aa5c305f3e56a8eeee7f5d52a0fcf202713494786b94da7d3fcca8e6) and released payment after [seller acceptance](https://sepolia.etherscan.io/tx/0x336b970850313b854477957dc70b72ba275cb88403eb5f991864a1d136af26f9). |
| 2 | V1 | 0.02 ETH | Buyer received a full refund before acceptance. |
| 3 | V1 | 0.01 ETH | Seller [raised a dispute](https://sepolia.etherscan.io/tx/0xd8def2c957e961196ceec9ca4d70b4b21cd8578f3b34fd9526f39ff316d2bb8c) and the [arbitrator awarded payment to the seller](https://sepolia.etherscan.io/tx/0xff648728f3a5f9718bef8ec524f5c4a4c4d43130f47af7dbc578c2ae5193bb43). |
| 4 | V2 | 10 USDC | Seller received **9.90 USDC** and the platform received **0.10 USDC**. |

### Follow the USDC payment

[Approval](https://sepolia.etherscan.io/tx/0x2a8f5510852823510ab529b8fd233556a8e550bc2fc7df3cd3e6efa322a094bf) → [Deposit](https://sepolia.etherscan.io/tx/0x2474c4b1ddfc0327d9037f413536f2811011ff0a848195ab9b5980b84c71c2a6) → [Acceptance](https://sepolia.etherscan.io/tx/0x5ea015ea88b5124daa25e2ec0ce2a819b87e7c8c0eb0128f8289594bd9bea55d) → [Release](https://sepolia.etherscan.io/tx/0xb855d471cb1fe1884e87f37d624ad61d4004eed6e1081360cbb67bdf183ad6b7)

The release receipt contains two USDC transfers from the proxy. With six decimals, 9,900,000 units went to the seller and 100,000 to the fee recipient. The buyer also owned the platform in this test, so the fee returned to the buyer's wallet. The proxy held zero USDC after settlement.

## How the agreement works

```mermaid
stateDiagram-v2
    [*] --> Created
    Created --> Funded : Buyer deposits
    Funded --> Refunded : Buyer cancels
    Funded --> Accepted : Seller accepts
    Accepted --> Released : Buyer releases
    Accepted --> Disputed : Buyer or seller disputes
    Disputed --> Released : Arbitrator awards seller
    Disputed --> Refunded : Arbitrator awards buyer
```

- **ETH** — Call `createEscrow(seller, arbitrator, amount)` with the amount in wei. Send that exact value with `depositFunds(id)`.
- **USDC** — Call `createUSDCEscrow(seller, arbitrator, amount)` in six-decimal units. Approve the **proxy** on the USDC contract, then call `depositFunds(id)` with zero ETH. The proxy checks the actual token balance increase.
- **Settlement** — Once the seller accepts, the buyer can release payment. Either party can open a dispute. Only the assigned arbitrator can resolve it with `resolveDispute(id, sellerWins)`.
- **Fees** — For new V2 agreements, the fee recipient is the owner at creation. Seller payouts deduct `amount / 100`, rounded down to whole base units. Refunds return the full deposit.

## Deployment and storage

Ethereum Sepolia · Chain ID `11155111`

| Contract | Address |
| --- | --- |
| ERC-1967 proxy · user entry point | [`0xBd843A025aFeeabf310Aba5C18d94aAd663d6b6B`](https://sepolia.etherscan.io/address/0xBd843A025aFeeabf310Aba5C18d94aAd663d6b6B) |
| [V1 implementation](src/EscrowV1.sol) | [`0x375cac8B1987e166C6e9723Ba2097Fb22d1018C8`](https://sepolia.etherscan.io/address/0x375cac8B1987e166C6e9723Ba2097Fb22d1018C8) |
| [V2 implementation](src/EscrowV2.sol) | [`0xbFBf322706f9472998215512911EA32E41E4f4F7`](https://sepolia.etherscan.io/address/0xbFBf322706f9472998215512911EA32E41E4f4F7) |
| Sepolia USDC | [`0x1c7D4B196Cb0C7B01d743Fbc6116a902379C7238`](https://sepolia.etherscan.io/address/0x1c7D4B196Cb0C7B01d743Fbc6116a902379C7238) |

The [deployment script](script/DeployEscrow.s.sol) initializes the proxy when it is created. The [upgrade script](script/UpgradeEscrow.s.sol) deploys V2 and calls `upgradeToAndCall` through the existing proxy. Only the owner can authorize an upgrade.

V2 inherits V1 and appends two mappings keyed by escrow ID. For older records, `paymentToken` defaults to the zero address (ETH) and `feeRecipient` defaults to the zero address (no fee). No migration or second initializer is required.

## Run locally

Install [Foundry](https://getfoundry.sh/) and Git. Local tests use mock USDC and require no wallet or RPC credentials.

```bash
git clone --recurse-submodules https://github.com/sameerrashid590-prog/sam-escrow.git
cd sam-escrow
forge build
forge test -vv
```

| Test suite | Passed | Coverage |
| --- | ---: | --- |
| [V1](test/EscrowV1.t.sol) | 26 | Role checks, deposits, releases, refunds, both dispute outcomes, reentrancy and transfer rollback |
| [Upgrade](test/EscrowUpgrade.t.sol) | 2 | Owner authorization and preservation of all six states with funds locked |
| [V2](test/EscrowV2.t.sol) | 5 | Asset separation, approvals, fee distribution, duplicate releases, chain checks and 256 fuzz runs for disputes |

**33 tests passed, 0 failed, 0 skipped.** Both dispute outcomes were tested locally. The live Sepolia dispute above covered a seller win.

## Verify the deployment

These read-only commands use a Sepolia RPC URL and require no private key. The fifth field of each record is its status. Values 4 and 5 mean released and refunded respectively.

```bash
export SEPOLIA_RPC_URL=https://ethereum-sepolia-rpc.publicnode.com
PROXY=0xBd843A025aFeeabf310Aba5C18d94aAd663d6b6B

cast implementation "$PROXY" --rpc-url "$SEPOLIA_RPC_URL"
cast call "$PROXY" "version()(uint256)" --rpc-url "$SEPOLIA_RPC_URL"
cast call "$PROXY" "paymentToken(uint256)(address)" 4 --rpc-url "$SEPOLIA_RPC_URL"

for id in 1 2 3 4; do
  echo "Escrow #$id"
  cast call "$PROXY" "getEscrow(uint256)((address,address,address,uint256,uint8,uint256))" "$id" --rpc-url "$SEPOLIA_RPC_URL"
done
```

## Trust assumptions

This is a testnet learning project. The owner can change the contract logic through upgrades. The arbitrator reviews evidence off-chain and awards the full settlement to one side. There is no dispute timeout, so funds can remain locked if the arbitrator becomes unavailable. USDC support is restricted to Ethereum Sepolia.

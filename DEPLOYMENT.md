# VolGuard — X Layer Testnet Deployment (VERIFIED ON-CHAIN)

**Network:** X Layer Testnet · **chainId 1952** · RPC `https://testrpc.xlayer.tech`
**Explorer:** https://www.oklink.com/xlayer-test
**Deployer:** `0xf36f14A81355D539c39b05a8c8f49543cdE17cB7`

## Contract addresses (verifiable)

| Contract | Address |
|---|---|
| **VolGuardHook** | `0x2CbB4Bb74b90e9461f1C9B9f49745f2CE26c8080` |
| **Dynamic-fee Pool (PoolId)** | `0x95b58551e30c21b9c7ae1c88a1fc7ac4be15b66c7c0f08c1b0da26c008b0b74d` |
| PoolManager (self-deployed V4) | `0x054f7250483F5E054f9Aa59Bd1a3E1571C701948` |
| Token VGA (currency0) | `0x874554329C1165801956f7Db9d25ABcdaC116624` |
| Token VGB (currency1) | `0xb4563731B26fAf2CC0CDfA9A5A706978A177D630` |
| PoolSwapTest (router) | `0xDB25dA2b9B5D4BDFB115F18C508d70C91A9DD4c6` |
| PoolModifyLiquidityTest | `0x4316607e14CFE5dD6C1d58227d4ae3C1d108FC11` |

Explorer link (hook): https://www.oklink.com/xlayer-test/address/0x2CbB4Bb74b90e9461f1C9B9f49745f2CE26c8080

## On-chain proof that the adaptive fee actually fires

Whale swap (60 tokens) — tx `0x54a4d0ffdbf8701bd95bb0f167461e1f2d240ba94323d9fff33bcd5b32f31a17`:

- Hook `FeeAdjusted` event: **totalFee = 40100 pips = 4.01%** (sizeFee 20000 = 2% maxed, volFee 19600 = 1.96%, deviation 98 bip).
- PoolManager `Swap` event `fee` field = **40100** → the PoolManager **actually charged 4.01%**, proving the override fee was enforced (not merely logged).

Live reads from the deployed hook (`quoteFee`):
- small trade → **1.27%**
- large trade → **3.23%**

(Values reflect the pool's current moved price, i.e. live volatility state.)

## Demo swap transactions
| Swap | Tx hash |
|---|---|
| small #1 | `0xd2b9f084ed7faab0184251cb754590f72bb0fb67d41b4869249880eb6742898c` |
| whale | `0x54a4d0ffdbf8701bd95bb0f167461e1f2d240ba94323d9fff33bcd5b32f31a17` |
| small #2 | `0x660337de7e041b55cea2b3f96cec91c43eec3f0b4f6f9a4f866403e4c503be69` |

## Reproduce
```bash
export PRIVATE_KEY=0x...   # funded X Layer testnet wallet
forge script script/DeployVolGuard.s.sol:DeployVolGuard \
  --rpc-url https://testrpc.xlayer.tech --broadcast --slow
```

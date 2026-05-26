# 🛡️ VolGuard Hook — Adaptive MEV-Insurance for Uniswap V4 on X Layer

> A Uniswap **V4 Hook** that turns any pool into a **volatility- and size-aware dynamic-fee market**.
> Calm markets stay cheap to attract volume; volatile markets and whale trades automatically pay more — compensating LPs and pricing out sandwich/MEV attackers.

Built for the **X Layer “Hook the Future” Hackathon** (co-initiated by X Layer × Uniswap × Flaunch).

---

## The problem

In a static-fee AMM, the fee never changes — so:

- During **calm markets**, LPs would happily accept more volume, but the fixed fee can be uncompetitive.
- During **volatile markets**, LPs get picked off by arbitrageurs and **sandwich/MEV bots**, while the fee stays the same — LPs eat the toxicity for free.

Retail LPs systematically lose to informed flow. That is a leading reason passive LPing underperforms.

## The idea: fees that defend the pool

`VolGuardHook` recomputes the swap fee **on every swap**, inside `beforeSwap`, using Uniswap V4’s native dynamic-fee mechanism:

```
fee = BASE_FEE
    + volatilitySurcharge   // how far price moved since the last swap
    + sizeSurcharge         // how large THIS swap is
fee = min(fee, MAX_FEE)     // hard-capped at 5%
```

| Market condition | What VolGuard does | Who benefits |
|---|---|---|
| Calm + small trade | Fee drops near the **0.05% floor** | Traders → more volume |
| Whale-sized trade | **Size surcharge** up to +2% | LPs → paid for price impact |
| Sharp price move | **Volatility surcharge** kicks in | LPs → MEV/sandwich becomes unprofitable |

The extra fee collected during volatility is effectively **MEV insurance paid to LPs** — turning toxic flow into LP revenue instead of bot profit.

## Why this matters for X Layer

X Layer is a low-cost, high-throughput trading environment. VolGuard makes pools on X Layer **safer for retail LPs** and **cheaper for honest traders**, directly supporting the chain’s retail-trading growth narrative.

---

## How it works (technical)

- The pool is created as a **dynamic-fee pool** (`key.fee == LPFeeLibrary.DYNAMIC_FEE_FLAG`).
- `VolGuardHook` requests only the `beforeSwap` permission (its address encodes exactly that flag, mined with `HookMiner`).
- On each swap it:
  1. reads the current pool price via `StateLibrary.getSlot0`,
  2. measures the relative price deviation since the previous swap (realized volatility, in bips),
  3. measures the size of the incoming swap,
  4. combines them into a fee, caps it at `MAX_FEE`, and returns it with the `OVERRIDE_FEE_FLAG`,
  5. emits `FeeAdjusted(...)` so dashboards can visualize the live fee.
- A `quoteFee(key, amount)` view lets any frontend preview the fee with **zero gas**.

### Parameters (all on-chain, public constants)

| Constant | Value | Meaning |
|---|---|---|
| `BASE_FEE` | 500 | 0.05% floor fee |
| `MAX_FEE` | 50_000 | 5% hard cap |
| `VOL_FEE_PER_BIP` | 200 | +0.02% fee per 1 bip of price move |
| `LARGE_SWAP_THRESHOLD` | 50e18 | swap size for full size-surcharge |
| `MAX_SIZE_FEE` | 20_000 | up to +2% from swap size |

*(Fees are in pips — hundredths of a basis point. 10,000 pips = 1%.)*

---

## Proof it works (local run)

`forge test` → **7/7 passing**, and the deploy script’s three demo swaps produced:

| Swap | Quoted fee | Why |
|---|---|---|
| small (1e18), calm | **0.09%** | base + tiny size |
| whale (60e18) | **~4.0%** | big size + price already moving |
| small again, post-dump | **5.0% (capped)** | volatility surcharge maxed out |

---

## Repo layout

```
src/VolGuardHook.sol              # the hook
test/VolGuardHook.t.sol           # 7 passing tests
script/DeployVolGuard.s.sol       # one-shot: V4 + hook + pool + liquidity + demo swaps
dashboard/                        # live fee dashboard (static, ethers.js)
```

## Run it yourself

```bash
forge test -vv                    # 7/7 green
# Deploy to X Layer testnet (self-deploys V4) or mainnet (uses canonical V4):
export PRIVATE_KEY=0x...
forge script script/DeployVolGuard.s.sol:DeployVolGuard \
  --rpc-url https://testrpc.xlayer.tech --broadcast      # testnet (chainId 1952)
# or  --rpc-url https://rpc.xlayer.tech                  # mainnet (chainId 196, canonical V4)
```

The deploy script ends by running three demo swaps (small → whale → small) and logging the
fee for each, so you can watch the fee adapt live.

---

## Deployed addresses — ✅ live & verified on X Layer testnet (chainId 1952)

| Contract | Address |
|---|---|
| **VolGuardHook** | [`0x2CbB4Bb74b90e9461f1C9B9f49745f2CE26c8080`](https://www.oklink.com/xlayer-test/address/0x2CbB4Bb74b90e9461f1C9B9f49745f2CE26c8080) |
| **Dynamic-fee Pool (PoolId)** | `0x95b58551e30c21b9c7ae1c88a1fc7ac4be15b66c7c0f08c1b0da26c008b0b74d` |
| PoolManager (self-deployed V4) | `0x054f7250483F5E054f9Aa59Bd1a3E1571C701948` |
| Token VGA / VGB | `0x8745…6624` / `0xb456…D630` |

On-chain proof (whale swap [`0x54a4d0…f31a17`](https://www.oklink.com/xlayer-test/tx/0x54a4d0ffdbf8701bd95bb0f167461e1f2d240ba94323d9fff33bcd5b32f31a17)):
the PoolManager `Swap` event recorded **fee = 40100 = 4.01%** — the override fee was actually enforced. See [`DEPLOYMENT.md`](./DEPLOYMENT.md).

*(Mainnet path uses the canonical Uniswap V4 PoolManager `0x360E68faCcca8cA495c1B759Fd9EEe466db9FB32`.)*

---

## License

MIT.

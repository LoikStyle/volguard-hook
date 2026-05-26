# VolGuard Hook — Hackathon Submission Pack

Everything here is ready to paste into the Google Form. Fields marked `‹FILL›` are filled after the on-chain deployment.

---

## 1. Project name
**VolGuard Hook — Adaptive MEV-Insurance for Uniswap V4**

## 2. One-liner
A Uniswap V4 hook that makes pool fees rise with swap size and volatility — protecting LPs from sandwich/MEV attacks while keeping calm-market trading cheap.

## 3. Track
DeFi / Market-making (dynamic fees, MEV protection)

## 4. Description (long)
Static-fee AMMs punish liquidity providers: during volatile markets, sandwich bots and arbitrageurs extract value while the fee stays flat, so LPs absorb the toxicity for free. VolGuard fixes this with Uniswap V4’s native dynamic-fee mechanism.

On **every** swap, inside `beforeSwap`, VolGuard recomputes the fee as:

`fee = BASE_FEE + volatilitySurcharge + sizeSurcharge`, hard-capped at 5%.

- **Calm + small trades** pay near the 0.05% floor → the pool stays competitive and attracts volume.
- **Whale-sized trades** pay a size surcharge (up to +2%) → LPs are paid for the price impact they cause.
- **Sharp price moves** trigger a volatility surcharge → sandwich/MEV attacks stop being profitable, and the extra fee accrues to LPs as *MEV insurance*.

A `quoteFee()` view exposes the live fee with zero gas, powering a real-time dashboard.

## 5. What’s innovative
- Reframes dynamic fees as **MEV insurance for LPs** — extra fees during toxic flow become LP revenue instead of bot profit.
- Uses **realized on-chain volatility** (price deviation between swaps) — no external oracle, fully self-contained, cheap, and works on any pool.
- Single-responsibility hook (only `beforeSwap`) → minimal attack surface, gas-light, composable.

## 6. Market value
- Directly improves LP returns on X Layer pools → attracts liquidity → deeper markets → better trader UX. A growth flywheel for X Layer’s retail-trading thesis.
- Drop-in for any token launch / market: deploy the hook, create a dynamic-fee pool, done.

## 7. How it’s built
- Solidity, Foundry, OpenZeppelin `uniswap-hooks` `BaseHook`.
- Hook address mined with `HookMiner` to encode the `beforeSwap` flag; deployed via CREATE2.
- Reads price via `StateLibrary.getSlot0`; returns the fee with `LPFeeLibrary.OVERRIDE_FEE_FLAG`.
- **7/7 Foundry tests passing**; one-shot deploy script that also self-deploys the full V4 stack on testnet and runs live demo swaps.

## 8. Deployed contracts (X Layer testnet, chainId 1952) — verifiable ✅
| Contract | Address |
|---|---|
| VolGuardHook | `0x2CbB4Bb74b90e9461f1C9B9f49745f2CE26c8080` |
| Dynamic-fee Pool (PoolId) | `0x95b58551e30c21b9c7ae1c88a1fc7ac4be15b66c7c0f08c1b0da26c008b0b74d` |
| PoolManager (self-deployed V4) | `0x054f7250483F5E054f9Aa59Bd1a3E1571C701948` |
| Network / chainId | X Layer testnet (1952) |
| Explorer | https://www.oklink.com/xlayer-test/address/0x2CbB4Bb74b90e9461f1C9B9f49745f2CE26c8080 |

**On-chain proof:** whale-swap tx `0x54a4d0ffdbf8701bd95bb0f167461e1f2d240ba94323d9fff33bcd5b32f31a17` — PoolManager `Swap` event `fee = 40100 = 4.01%`, i.e. the adaptive override fee was actually enforced. Full evidence in `DEPLOYMENT.md`.

## 9. Demo video
`‹FILL — YouTube/Loom link›` (script in `DEMO.md`)

## 10. Repo
`‹FILL — GitHub link›`

## 11. Required social post
See `DEMO.md` → “Tweet”. Must tag **@XLayerOfficial @Uniswap @flapdotsh**.

## 12. Team / contact
`‹FILL — name, email, telegram/twitter handle›`

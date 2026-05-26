# VolGuard — Demo Video Script & Social Post

## 🎬 Demo video script (target 90–120s)

**[0:00–0:12] Hook the viewer**
> “Liquidity providers lose money to MEV bots every volatile minute. VolGuard is a Uniswap V4 hook that fights back — by making the fee itself adaptive.”
Screen: title slide “🛡️ VolGuard — Adaptive MEV-Insurance for Uniswap V4 on X Layer”.

**[0:12–0:30] The idea**
> “Fees stay near 0.05% in calm markets to attract volume. But the moment a whale trades or the price whipsaws, VolGuard raises the fee — up to 5% — and that extra fee goes to LPs as MEV insurance.”
Screen: the README table (calm/whale/volatile rows).

**[0:30–0:55] The code**
> “It’s one focused hook. On every swap, `beforeSwap` reads the live price, measures volatility and trade size, and returns an overridden dynamic fee.”
Screen: scroll `src/VolGuardHook.sol` `_beforeSwap`. Then `forge test` → **7/7 passing**.

**[0:55–1:25] It’s LIVE on X Layer**
> “This isn’t a slide — it’s deployed on X Layer testnet.”
Screen: open OKLink to the hook address. Then the terminal showing the deploy run:
small swap **0.09%** → whale swap **4.01%** → and the PoolManager Swap event proving fee = 40100 was actually charged.

**[1:25–1:45] Dashboard + close**
> “Our live dashboard reads the fee straight from the chain — watch it climb with trade size. VolGuard: cheaper for honest traders, safer for LPs, a growth flywheel for X Layer.”
Screen: `dashboard/index.html` showing the fee cards. End on contract address + “Built for Hook the Future”.

### Recording tips
- Run `forge test -vv` and the deploy script beforehand; capture the colored output.
- Open `dashboard/index.html` in a browser (double-click the file).
- Keep the OKLink contract page in a tab to show real on-chain presence.

---

## 🐦 Required tweet (tag @XLayerOfficial @Uniswap @flapdotsh)

**Main tweet:**
> 🛡️ Introducing VolGuard — a @Uniswap V4 Hook live on @XLayerOfficial that turns pool fees into MEV insurance for LPs.
>
> Calm markets → ~0.05% fee. Whales & volatility → up to 5%, paid to LPs. Sandwich bots priced out. 🧵
>
> Built for #HookTheFuture with @flapdotsh 👇

**Reply 1:**
> On every swap, `beforeSwap` reads live price, measures realized volatility + trade size, and returns an adaptive dynamic fee — no oracle, fully on-chain.
>
> 7/7 Foundry tests ✅ · deployed & verified on X Layer testnet.

**Reply 2:**
> Proof it’s real: on a whale swap the PoolManager charged exactly 4.01% — the override fee enforced on-chain.
>
> Hook: 0x2CbB4Bb74b90e9461f1C9B9f49745f2CE26c8080
> Explorer: oklink.com/xlayer-test/address/0x2CbB4Bb74b90e9461f1C9B9f49745f2CE26c8080

**Reply 3 (optional, with video):**
> Live fee dashboard + 90s demo 👇 [attach video]
> Cheaper for honest traders, safer for LPs, a liquidity flywheel for @XLayerOfficial. #Uniswap #DeFi #MEV

---

## Submission checklist
- [ ] Push repo to GitHub (public) → paste link in form
- [ ] Record + upload demo video → paste link
- [ ] Post the tweet tagging @XLayerOfficial @Uniswap @flapdotsh → paste link
- [ ] Fill team/contact in `SUBMISSION.md`
- [ ] Submit Google Form: https://docs.google.com/forms/d/e/1FAIpQLSdH_ZfkA7qREpVciUrTVBy9zZHssvBgbvATVzkt0Sog_usq2Q/viewform
- [ ] (Optional) Deploy to X Layer mainnet for the strongest entry

# Morpho Midnight Adapter (Cantina) - working notes

Scope: morpho-org/vault-v2 @ bbeda7b27ae80abcf070e0158cb8a31e87bb2286, src/adapters/midnight (+ Midnight core @ 4e2570e for context).
Env: forge 1.5.1, solc 0.8.37/0.8.28/0.8.34 installed into ~/.svm. Build needs: lib/* submodules cloned at pinned SHAs,
`forge build lib/midnight/src/Midnight.sol` (artifact), test deployCode paths patched to out/*.json, `--skip test/periphery/*`.
43/315 baseline tests fail in my env (they use `forge-config: isolate=true`, so env artifact, not product bugs).

## STATUS: no confirmed High/Medium yet.

## Hypotheses TESTED AND DISPROVED (do not submit)
H-A  setConsumed(group0, uint128.max) permanently blocks forceDeallocate (IKR).
     DISPROVED: tick 0 price rounds to 0 => sellerAssets 0 => consumed unchanged => take succeeds.
H-B  Hostile enterGate re-enters Midnight.take while adapter.inForceDeallocate==true and adapter.isRatified() blindly returns
     CALLBACK_SUCCESS (forged adapter-maker offers => steal credit in other markets).
     DISPROVED: Midnight calls canIncreaseCredit/canIncreaseDebt via STATICCALL (view interface) -> StateChangeDuringStaticCall.
     (poc/morpho/PocHostileGate.t.sol shows the revert.) Still a fragile design: the blanket bypass is only safe because gates are view.

## Reviewed, no issue found
timelock/submit/abdicate flow, multicall delegatecall msg.sender/msg.data, removeMarket swap-pop, onBuy rate math,
onSell shortfall distribution, duration caps, forceRemove, ratifier signature/nonce logic, IKR gate admit/unadmit, factory salting.

## Low / Info leads (unverified or no impact)
- IKRCompatibleEnterGate.unadmit() has no access control (only clears transient state in same tx; no impact found).
- inForceDeallocate makes isRatified accept ANY offer: defense-in-depth suggestion (bind to the exact offer hash).
- onBuy/onSell can revert on zero amortized value (division by zero) -> dust DoS of a trade, documented as "can revert".

## Not yet covered
Fuzzing rate rounding, loss-factor (bad debt) interactions across markets, nested-vault/caps interactions, WhitelistEnterSubGate sig logic edge cases.

## Fuzz round (poc/morpho/ValuationFuzz.t.sol) - 5000 runs each, all PASS (no bug)
- buy: value (idle + realAssets) not created or destroyed beyond rounding.
- sale (random tick, partial size, time elapsed): no instant value loss for non-forceSellable (shortfall absorbed in rates).
- forceDeallocate (random size, fees 0-3 cbp, time): vault never ends poorer.
Still unexplored: bad-debt (lossFactor>0) combined with sales/buys/caps, nested vaults, multi-market shortfall edge (loop break), maturity-crossing.

## Bad-debt fuzz (poc/morpho/BadDebtFuzz.t.sol) - 4000 runs each, bad debt asserted created every run, all PASS (no bug)
- realAssets <= live undiscounted net credit after a loss.
- After a loss: forceDeallocate / sale at random tick / sync (deallocate 0) / extra buy in the lossy market: no value created or destroyed beyond rounding.
Remaining unexplored: multi-market shortfall loop early-break, cap/duration-cap interplay across maturities, loss during an in-flight sale callback, nested vaults, real VaultV2 (not mock) end-to-end.

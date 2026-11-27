# BriVault (CodeHawks 2025-11-brivault) – audit notes

Repo: https://github.com/CodeHawks-Contests/2025-11-brivault  (scope: src/briVault.sol, src/briTechToken.sol)
Status: manual review only. Findings are NOT yet confirmed with a Foundry PoC (forge not installed in this session).

## High / Critical
H1  Inherited ERC4626 mint/redeem/withdraw(assets,receiver,owner) not overridden -> bypass all event rules
    (deposit after start via mint(); losers redeem pro-rata any time; fee skipped on mint()).
H2  cancelParticipation refunds stakedAsset[msg.sender] but burns only balanceOf(msg.sender); shares are transferable
    -> transfer shares to accomplice, cancel, keep refund AND shares (double spend).
H3  withdraw() pays balanceOf * finalizedVaultAsset / totalWinnerShares, but totalWinnerShares is a snapshot from joinEvent.
    deposit after joinEvent (or share transfer) -> payout > entitlement, drains pool, later winners revert.
H4  joinEvent callable repeatedly -> usersAddress duplicates -> totalWinnerShares double counted; also multi-country
    recording (userSharesToCountry old country never cleared) -> winners underpaid, funds stuck.
H5  cancelParticipation after joinEvent does not clean userSharesToCountry / usersAddress / numberOfParticipants /
    totalParticipantShares -> totalWinnerShares includes burned shares -> winners underpaid, funds stuck.

## Medium
M1  deposit(): stakedAsset[receiver] = stakeAsset (overwrite, not +=) -> 2nd deposit makes cancel refund too little but burns all shares.
M2  deposit(): shares minted to msg.sender, accounting credited to receiver -> ERC4626 violation; attacker can overwrite
    a victim's stakedAsset with a dust amount (victim loses funds on cancel).
M3  setWinner -> _getWinnerShares loops unbounded usersAddress; spam joinEvent (duplicates) -> OOG, winner can never be set.
M4  totalWinnerShares == 0 (nobody on winning team) -> withdraw div-by-zero, all funds locked, no owner sweep/refund path.
M5  Share-price donation/inflation: _convertToShares uses raw token balance; low minimumAmount + direct donation -> victim mints 0 shares.
    (Note: the custom _convertToShares(uint256) is an overload, does not override OZ's internal one.)
M6  Owner trust: setCountry callable any time (can rename teams after bets); setWinner has no oracle; empty-string team
    name lets users who never joined pass the winner check (userToCountry "" == winner "").

## Low / Info
L1  Boundary inconsistency: deposit/cancel use >= eventStartDate, joinEvent uses >.
L2  Constructor: no validation of start>now, end>start, participationFeeAddress!=0 (fee transfer to 0 reverts -> deposits DoS).
L3  BriTechToken.mint() unrestricted repeat-callable by owner (no cap). Vault and token share name/symbol "BriTechLabs"/"BTT".
L4  Missing Deposit event / maxDeposit not reflecting closed window; unused vars stakedAmount, totalAssetsShares; Ownable imported via relative path.
L5  No reentrancy guard / pause; fee-on-transfer & rebasing tokens unsupported (README says ERC20 only).

---
# Team report reviews
R1  "deposit() stake to receiver, shares to msg.sender -> double claim"  => ACCEPT with notes
    - Math checked by hand: 4.925 stake/shares, redeem 4.925*9.85/14.775 = 3.283, profit ~3.21. Correct.
    - Must state step 4 depends on inherited ERC4626 redeem() being open (my H1); not mentioned in report.
    - Fix incomplete: mint-to-receiver alone still leaves transferable-shares + cancel double spend (H2) and stakedAsset overwrite (M1).
    - Duplicate risk high (overlaps H2/M2). PoC link not opened/run by me.

R2  "second deposit overwrites stakedAsset (= vs +=)"  => ACCEPT with notes (Medium, maybe Low-Med)
    - Valid, same as my M1. Math correct: 2x4.925 deposited, refund 4.925, all 9.85 shares burned, 4.925 lost.
    - Weak as written: self-inflicted loss, no attacker. Strengthen with third-party variant: deposit(dust, receiver=victim) overwrites victim stake (M2).
    - Lost funds are not "stuck forever": they stay in pool and go to winners; say so accurately.
    - Fix += is right but must also fix shares-to-receiver mismatch (R1). Duplicate risk high. PoC needed.
    - R2 severity confirmed by user: MEDIUM.

R3  "Losers exit via inherited ERC4626 redeem()/withdraw(assets,..)"  => ACCEPT, HIGH (= my H1)
    - Valid, math checked: loser redeems 4.925, vault left 4.925 < finalizedVaultAsset 9.85, winner withdraw() reverts (ERC20InsufficientBalance from token).
    - Add: same hole lets anyone exit before/during event, and mint() bypasses the deposit deadline and fee.
    - VERY high duplicate risk (most obvious bug). Fix is fine; add maxRedeem/maxWithdraw/maxMint = 0.

## PoC EXECUTED (forge 1.5.1, solc 0.8.30, OZ v5.1.0) - poc/BriVaultPoc.t.sol - 6/6 pass
R1 confirmed (profit ~3.208 tokens). R2 confirmed (refund 4.925 of 9.85). R3 confirmed (loser gets 4.925, winner withdraw reverts).
M2 confirmed (victim refund 0.0002955 of 9.85). H2 confirmed (A refund + B redeem = 8.208 for a 5 deposit). H3 confirmed (attacker payout 9.456, honest winner reverts).
Setup: clone repo, install OZ+forge-std into lib/, remappings @openzeppelin/contracts/=lib/openzeppelin-contracts/contracts/ and forge-std/=lib/forge-std/src/.

R4  "joinEvent many times -> double count + setWinner DoS"  => ACCEPT part 1 (High/Med-High), FIX part 2 (DoS overstated)
    - EXECUTED (poc/BriVaultPoc2.t.sol): totalWinnerShares 19.7 vs real 9.85; each winner gets 2.4625; 4.925 locked, share supply 0 (no one can claim).
    - DoS: setWinner costs ~1,293 gas/entry (3.88M at 3000 entries). Need ~23k+ entries to exceed 30M block limit, NOT "thousands". Cheap only on L2.
    - "All deposits locked" is weak: inherited redeem() (R3) still lets users exit. Present DoS as Medium/secondary.

R5  "unbounded usersAddress -> setWinner gas DoS"  => DUPLICATE of R4 part 2 / my M3. Do NOT submit separately; merge into R4. Medium at best.
    - No numbers/PoC; ~23k entries needed (measured 1,293 gas/entry); "funds locked indefinitely" weakened by open redeem() (R3).
    - Same root cause as R4 (no duplicate check in joinEvent) -> would be dedup'd.

R6  "Inherited redeem() early withdrawal"  => DUPLICATE of R3 (= my H1), weaker. Do NOT submit; merge into R3.
    - EXECUTED (poc/BriVaultPoc3.t.sol): early redeem returns 4.925; mint() works after start with no fee.
    - Misses the real damage: losers exit after result / winner withdraw() reverts (R3). Fix must also override withdraw(assets,receiver,owner), mint, and max*().

R7  "Multiple deposits overwrite stakedAsset" => DUPLICATE of R2 (third copy). Do NOT submit again. Medium, not High. Already executed (poc/BriVaultPoc.t.sol test_R2_overwrite).

R8  "deposit receiver mismatch (stake->receiver, shares->msg.sender)" => MERGE INTO R1 (same root cause). Medium as standalone.
    - EXECUTED (poc/BriVaultPoc4.t.sol): deposit(5,bob): alice holds shares but can't join; bob joins with 0 recorded shares; bob cancels and receives alice's 4.925.
    - Report understates impact: real impact is theft (R1), and "permanently inaccessible" is wrong (bob can cancel, alice can redeem).

R9  "cancelParticipation leaves stale winner accounting" => ACCEPT (= my H5), High-Medium. Related to R4 (same family: totalWinnerShares denominator wrong) but different root cause (cancel path), so submit separately.
    - EXECUTED (poc/BriVaultPoc5.t.sol).

R10 "cancelParticipation leaves joined shares in winner count" => DUPLICATE of R9 (same root cause, same fix). Merge. Numbers (2.4625 paid, 2.4625 locked) are correct by hand and same mechanism as the R9 PoC.

R11 "Unrestricted inherited ERC4626 withdrawal lets losers withdraw" => DUPLICATE of R3 (and R6). Merge. Already executed (poc/BriVaultPoc.t.sol test_R3_redeem_bypass). Fix omits mint() and max*().

R12 "Inherited mint() skips fee, minimum, start-date check" => ACCEPT facts, but MERGE into R3 (same root cause: inherited ERC4626 functions not overridden; same fix). Medium/Low-Med if kept separate.
    - Executed (poc/BriVaultPoc3.t.sol): mint after start succeeds, deposit reverts.
    - Late shares cannot join the event (joinEvent needs stakedAsset>0 and pre-start), so impact = lost fee + pool/share distortion. Stronger use: deposit tiny, join, then mint() big (no stake record) -> same payout inflation as H3.
    - Remove internal "bug 1/2" references before submitting.

R13 "No bettor on winning team -> pot locked" => ACCEPT, Medium (= my M4). Separate root cause (no refund/sweep path). EXECUTED poc/BriVaultPoc6.t.sol: withdraw reverts didNotWin, setWinner can't be redone, pot locked; only exit is inherited redeem (R3).
    - Remove "bug 1" reference. Judges may call it edge case/low; strengthen with probability (48 teams) and no owner recovery.

R14 "Transferable shares let a winner claim others' rewards" => ACCEPT, High. Executed poc/BriVaultPoc7.t.sol. Same root family as my H3 (withdraw uses balanceOf vs recorded shares) - judges may group with deposit-after-join/mint().
    - Add Sybil case: attacker bets on 2 teams with 2 accounts, moves loser's shares to winner account -> takes whole pot.
    - Fix non-transferable shares is incomplete: deposit-after-join and mint() still inflate balanceOf. Real fix: pay out using recorded userSharesToCountry, not balanceOf.

R15 "Users can withdraw vault assets without winning" => DUPLICATE of R3 (4th copy: R3, R6, R11, R15). Weakest version: no numbers, no PoC, no loser-exit/winner-revert impact, misses mint(). Reject as separate submission.

R16 "users can join the event multiple times" => DUPLICATE of R4 (part 1). Weaker: no numbers, no PoC, no locked-funds impact. Reject as separate submission.

=== FINAL TRIAGE of team's 11 findings (verified by executed PoCs unless noted) ===
SUBMIT (7): #9 inherited redeem/withdraw/mint (High, +#5 merged) | #11 receiver mismatch double claim (High, +#2 merged) | #8 share transfer drains pot (High, replaces #4) |
            #7 repeated joinEvent double count (High, +#1 DoS merged, DoS claim must be corrected to ~23k entries) | #3 cancel leaves stale winner shares (Med-High) |
            #10 stakedAsset overwrite (Med, add third-party overwrite) | #6 no bettor on winner (Med).
MERGE/REJECT: #1->#7, #2->#11, #4->#8, #5->#9.
NOT YET SUBMITTED / optional: deposit-after-join & mint-after-join payout inflation (same root cause as #8: payout uses balanceOf), share-price donation inflation (M5, unexecuted), owner-trust items (setCountry any time, empty team name).

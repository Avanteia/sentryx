// SPDX-License-Identifier: MIT
pragma solidity 0.8.37;

import "./MidnightAdapterTest.sol";

contract PocFuzz is MidnightAdapterTest {
    using MathLib for uint256;

    function _val() internal view returns (uint256) {
        return loanToken.balanceOf(address(parentVault)) + adapter.realAssets();
    }

    /// A buy must not create value: realAssets right after ~= assets paid (rounding only).
    function testFuzz_buyNoValueCreated(uint256 assets, uint256 duration, uint256 tickSeed, uint256 wait) public {
        assets = bound(assets, 1e3, 1e24);
        duration = bound(duration, 1 hours, 365 days);
        uint256 tick = bound(tickSeed, TickLib.priceToTick(0.5e18, DEFAULT_TICK_SPACING), MAX_TICK);
        tick = tick / DEFAULT_TICK_SPACING * DEFAULT_TICK_SPACING;
        deal(address(loanToken), address(parentVault), 1e30);
        deal(storedCollaterals[0].token, address(this), 1e36);
        deal(storedCollaterals[1].token, address(this), 1e36);
        uint256 before = _val();
        Offer memory o = makeBuyOffer(duration, assets, tick);
        midnight.supplyCollateral(o.market, 0, o.maxUnits, taker);
        midnight.supplyCollateral(o.market, 1, o.maxUnits, taker);
        take(o);
        uint256 afterV = _val();
        console2.log("before", before);
        console2.log("after ", afterV);
        // value after buy should be <= before (+ small rounding); if it is much larger, realAssets overstates
        uint256 tol = afterV / 1e12 + 1e3;
        assertLe(afterV, before + tol, "value created by buy");
        // and the first-instant haircut should not be large either
        assertGe(afterV + afterV / 1e6 + 1e3, before, "value destroyed by buy");
    }

    /// Partial sale at a random price (possibly below amortized value) must not create value beyond
    /// the realised gain, and a shortfall must not destroy value (absorbed in rates).
    function testFuzz_saleValue(uint256 assets, uint256 duration, uint256 sellTickSeed, uint256 wait, uint256 frac)
        public
    {
        assets = bound(assets, 1e6, 1e24);
        duration = bound(duration, 1 days, 365 days);
        wait = bound(wait, 0, duration);
        frac = bound(frac, 1, 1e18);
        deal(address(loanToken), address(parentVault), 1e30);
        deal(address(loanToken), taker, 1e30);
        deal(storedCollaterals[0].token, address(this), 1e36);
        deal(storedCollaterals[1].token, address(this), 1e36);
        Offer memory o = makeBuyOffer(duration, assets, MAX_TICK);
        midnight.supplyCollateral(o.market, 0, o.maxUnits, taker);
        midnight.supplyCollateral(o.market, 1, o.maxUnits, taker);
        take(o);
        skip(wait);
        uint256 netCredit = adapter.marketData(_marketId(o.market)).netCredit;
        uint256 units = netCredit.mulDivDown(frac, 1e18);
        if (units == 0) return;
        uint256 tick = bound(sellTickSeed, TickLib.priceToTick(0.5e18, DEFAULT_TICK_SPACING), MAX_TICK);
        tick = tick / DEFAULT_TICK_SPACING * DEFAULT_TICK_SPACING;
        Offer memory s = makeSellOffer(o.market, units, tick);
        uint256 before = _val();
        try this.takeWithAccrual(s, "", taker, address(0)) {}
        catch {
            return; // guardrail reverted: fine
        }
        uint256 afterV = _val();
        console2.log("before", before);
        console2.log("after ", afterV);
        // no instant loss for non-forceSellable (shortfall absorbed), tolerance for rounding
        assertGe(afterV + afterV / 1e9 + 1e3, before, "value destroyed by sale");
    }

    /// In-kind redemption (forceDeallocate) must never leave the vault poorer (it should gain unearned interest).
    function testFuzz_forceDeallocateValue(uint256 assets, uint256 duration, uint256 wait, uint256 frac, uint256 fee)
        public
    {
        assets = bound(assets, 1e6, 1e24);
        duration = bound(duration, 1 days, 365 days);
        wait = bound(wait, 0, duration);
        frac = bound(frac, 1, 1e18);
        fee = bound(fee, 0, 3);
        for (uint256 i = 0; i <= 6; i++) {
            midnight.setDefaultSettlementFee(address(loanToken), i, fee * CBP * (i == 0 ? 1 : i));
        }
        deal(address(loanToken), address(parentVault), 1e30);
        deal(storedCollaterals[0].token, address(this), 1e36);
        deal(storedCollaterals[1].token, address(this), 1e36);
        Offer memory o = makeBuyOffer(duration, assets, MAX_TICK);
        midnight.supplyCollateral(o.market, 0, o.maxUnits, taker);
        midnight.supplyCollateral(o.market, 1, o.maxUnits, taker);
        take(o);
        skip(wait);
        bytes32 id = _marketId(o.market);
        uint256 net = adapter.marketData(id).netCredit;
        uint256 a = net.mulDivDown(frac, 1e18);
        if (a == 0) return;
        deal(address(loanToken), address(this), a * 2);
        uint256 before = _val();
        try this.fd(o.market, a) {} catch { return; }
        uint256 afterV = _val();
        console2.log("before", before);
        console2.log("after ", afterV);
        assertGe(afterV + afterV / 1e9 + 1e3, before, "IKR left vault poorer");
    }

    function fd(Market memory m, uint256 a) external {
        forceDeallocate(m, a);
    }
}

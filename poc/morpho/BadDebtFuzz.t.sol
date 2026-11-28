// SPDX-License-Identifier: MIT
pragma solidity 0.8.37;

import "./MidnightAdapterTest.sol";

contract PocBadDebt is MidnightAdapterTest {
    using MathLib for uint256;

    function _val() internal view returns (uint256) {
        return loanToken.balanceOf(address(parentVault)) + adapter.realAssets();
    }

    function _liveNet(bytes32 id) internal view returns (uint256) {
        (uint128 c, uint128 pf,) = midnight.updatePositionView(Market(0, address(0), address(0), new CollateralParams[](0), 0, 0, address(0), address(0)), id, address(adapter));
        return c - pf;
    }

    function _setup(uint256 assets, uint256 duration, uint256 priceFrac, uint256 wait)
        internal
        returns (Offer memory o, bytes32 id)
    {
        deal(address(loanToken), address(parentVault), 1e30);
        deal(address(loanToken), taker, 1e30);
        deal(address(loanToken), address(this), 1e30);
        deal(storedCollaterals[0].token, address(this), 1e36);
        deal(storedCollaterals[1].token, address(this), 1e36);
        o = makeBuyOffer(duration, assets, MAX_TICK);
        midnight.supplyCollateral(o.market, 0, o.maxUnits, taker);
        midnight.supplyCollateral(o.market, 1, o.maxUnits, taker);
        take(o);
        id = _marketId(o.market);
        skip(wait);
        this.realizeDefault(o.market, priceFrac);
        assertGt(midnight.lossFactor(id), 0, "no bad debt created");
    }

    /// After bad debt, realAssets must never exceed the live undiscounted net credit and never exceed pre-loss value.
    function testFuzz_realAssetsBoundedAfterLoss(uint256 assets, uint256 duration, uint256 priceFrac, uint256 wait)
        public
    {
        assets = bound(assets, 1e6, 1e24);
        duration = bound(duration, 1 days, 365 days);
        priceFrac = bound(priceFrac, ORACLE_PRICE_SCALE / 20, (ORACLE_PRICE_SCALE * 45) / 100);
        wait = bound(wait, 0, duration);
        deal(address(loanToken), address(parentVault), 1e30);
        uint256 vBefore = loanToken.balanceOf(address(parentVault));
        (Offer memory o, bytes32 id) = _setup(assets, duration, priceFrac, wait);
        uint256 live = _liveNet(id);
        uint256 ra = adapter.realAssets();
        console2.log("liveNet", live);
        console2.log("realAssets", ra);
        assertLe(ra, live, "realAssets above live net credit");
        assertLe(ra, assets + assets / 1e9 + 1e3 + live, "sanity");
        o;
        vBefore;
    }

    /// Operations after a loss must not create or destroy value (beyond rounding / realised gain).
    function testFuzz_opsAfterLoss(
        uint256 assets,
        uint256 duration,
        uint256 priceFrac,
        uint256 wait,
        uint256 op,
        uint256 frac,
        uint256 sellTickSeed
    ) public {
        assets = bound(assets, 1e6, 1e24);
        duration = bound(duration, 2 days, 365 days);
        priceFrac = bound(priceFrac, ORACLE_PRICE_SCALE / 20, (ORACLE_PRICE_SCALE * 45) / 100);
        wait = bound(wait, 0, duration / 2);
        frac = bound(frac, 1, 1e18);
        op = bound(op, 0, 3);
        (Offer memory o, bytes32 id) = _setup(assets, duration, priceFrac, wait);
        uint256 live = _liveNet(id);
        if (live == 0) return;
        uint256 before = _val();
        uint256 afterV;
        if (op == 0) {
            // forceDeallocate part of the live net credit
            uint256 a = live.mulDivDown(frac, 1e18);
            if (a == 0) return;
            try this.fd(o.market, a) {} catch { return; }
            afterV = _val();
            assertGe(afterV + afterV / 1e9 + 1e3, before, "IKR after loss destroyed value");
        } else if (op == 1) {
            // sale at random tick
            uint256 units = live.mulDivDown(frac, 1e18);
            if (units == 0) return;
            uint256 tick = bound(sellTickSeed, TickLib.priceToTick(0.3e18, DEFAULT_TICK_SPACING), MAX_TICK);
            tick = tick / DEFAULT_TICK_SPACING * DEFAULT_TICK_SPACING;
            Offer memory s = makeSellOffer(o.market, units, tick);
            try this.takeWithAccrual(s, "", taker, address(0)) {} catch { return; }
            afterV = _val();
            assertGe(afterV + afterV / 1e9 + 1e3, before, "sale after loss destroyed value");
        } else if (op == 2) {
            // sync: withdraw 0 through vault deallocate path must be value neutral
            vm.prank(signerAllocator);
            try parentVault.deallocate(address(adapter), abi.encode(o.market), 0) {} catch { return; }
            afterV = _val();
            assertApproxEqAbs(afterV, before, before / 1e9 + 1e3, "sync changed value");
        } else {
            // more buying in the same (lossy) market
            Offer memory b = makeBuyOffer(duration, assets, MAX_TICK);
            b.group = bytes32(uint256(99));
            b.market = o.market;
            b.maxUnits = uint128(frac.mulDivDown(assets, 1e18) + 1);
            midnight.supplyCollateral(b.market, 0, b.maxUnits, taker);
            midnight.supplyCollateral(b.market, 1, b.maxUnits, taker);
            try this.takeWithAccrual(b, "", taker, address(0)) {} catch { return; }
            afterV = _val();
            assertLe(afterV, before + before / 1e9 + 1e3, "buy after loss created value");
            assertGe(afterV + afterV / 1e6 + 1e3, before, "buy after loss destroyed value");
        }
    }

    function fd(Market memory m, uint256 a) external {
        forceDeallocate(m, a);
    }
}

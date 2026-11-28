// SPDX-License-Identifier: MIT
pragma solidity 0.8.37;

import "./MidnightAdapterTest.sol";

/// LEARNING EXAMPLE: "Can an allocator block in-kind redemptions with setConsumed?"
/// We reuse the project's own test setup (MidnightAdapterTest) so we do not build it ourselves.
contract LearnIKR is MidnightAdapterTest {
    function testLearn_setConsumedDoesNotBlockIKR() public {
        // 1) the adapter buys 1e18 of credit in a market (helper from the project's tests)
        Offer memory offer = buy(7 days, 1e18);
        skip(1);

        // 2) give this test contract tokens to pay for an in-kind redemption
        deal(address(loanToken), address(this), 1e18);

        // 3) baseline: in-kind redemption (forceDeallocate) works
        uint256 vaultBefore = loanToken.balanceOf(address(parentVault));
        forceDeallocate(offer.market, 0.1e18);
        console2.log("vault received (first redemption):", loanToken.balanceOf(address(parentVault)) - vaultBefore);

        // 4) the IDEA: an allocator "cancels" group 0 by setting consumed to the maximum
        vm.prank(signerAllocator);
        adapter.setConsumed(bytes32(0), type(uint128).max);

        // 5) if the idea were a bug, this would revert. It does NOT revert -> idea is FALSE.
        vaultBefore = loanToken.balanceOf(address(parentVault));
        forceDeallocate(offer.market, 0.1e18);
        console2.log("vault received (after setConsumed max):", loanToken.balanceOf(address(parentVault)) - vaultBefore);
        assertEq(loanToken.balanceOf(address(parentVault)) - vaultBefore, 0.1e18, "IKR still works");
    }
}

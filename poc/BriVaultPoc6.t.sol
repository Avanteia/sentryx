// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test, console} from "forge-std/Test.sol";
import {BriVault} from "../src/briVault.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {MockERC20} from "./MockErc20.t.sol";
contract Poc6 is Test {
    function test_R13_no_winner_bettors_locks_pot() public {
        address u1 = makeAddr("u1"); address owner = makeAddr("owner");
        MockERC20 t = new MockERC20("M","M"); t.mint(u1,100 ether);
        uint256 start = block.timestamp + 2 days; uint256 end_ = start + 31 days;
        vm.prank(owner);
        BriVault v = new BriVault(IERC20(address(t)), 150, start, makeAddr("fee"), 0.0002 ether, end_);
        string[48] memory c; for (uint i; i<48; i++) c[i] = vm.toString(i);
        vm.prank(owner); v.setCountry(c);
        vm.startPrank(u1); t.approve(address(v), type(uint256).max);
        v.deposit(10 ether, u1); v.joinEvent(1); vm.stopPrank();
        vm.warp(end_+1); vm.prank(owner); v.setWinner(0);
        console.log("totalWinnerShares:", v.totalWinnerShares());
        vm.prank(u1); vm.expectRevert(BriVault.didNotWin.selector); v.withdraw();
        vm.prank(owner); vm.expectRevert(BriVault.WinnerAlreadySet.selector); v.setWinner(1);
        console.log("locked in vault:", t.balanceOf(address(v)));
        // only escape: inherited redeem (R3 hole)
        uint256 sh = v.balanceOf(u1); vm.prank(u1); v.redeem(sh, u1, u1);
        console.log("escaped only via inherited redeem():", t.balanceOf(u1) - 90 ether);
    }
}

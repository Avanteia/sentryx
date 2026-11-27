// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test, console} from "forge-std/Test.sol";
import {BriVault} from "../src/briVault.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {MockERC20} from "./MockErc20.t.sol";
contract Poc5 is Test {
    function test_R9_cancel_leaves_stale_winner_shares() public {
        address u1 = makeAddr("u1"); address u2 = makeAddr("u2");
        MockERC20 t = new MockERC20("M","M"); t.mint(u1,100 ether); t.mint(u2,100 ether);
        uint256 start = block.timestamp + 2 days; uint256 end_ = start + 31 days;
        address owner = makeAddr("owner");
        vm.prank(owner);
        BriVault v = new BriVault(IERC20(address(t)), 150, start, makeAddr("fee"), 0.0002 ether, end_);
        string[48] memory c; for (uint i; i<48; i++) c[i] = vm.toString(i);
        vm.prank(owner); v.setCountry(c);
        vm.prank(u1); t.approve(address(v), type(uint256).max);
        vm.prank(u2); t.approve(address(v), type(uint256).max);
        vm.prank(u1); v.deposit(10 ether, u1); vm.prank(u1); v.joinEvent(0);
        vm.prank(u2); v.deposit(10 ether, u2); vm.prank(u2); v.joinEvent(0);
        vm.prank(u1); v.cancelParticipation();
        vm.warp(end_+1); vm.prank(owner); v.setWinner(0);
        console.log("totalWinnerShares:", v.totalWinnerShares(), " real supply:", v.totalSupply());
        uint a = t.balanceOf(u2);
        vm.prank(u2); v.withdraw();
        console.log("honest winner payout:", t.balanceOf(u2)-a, " (fair 9.85e18)");
        console.log("stuck in vault:", t.balanceOf(address(v)), " supply:", v.totalSupply());
    }
}

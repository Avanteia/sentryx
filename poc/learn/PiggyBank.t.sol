// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {PiggyBank} from "../src/PiggyBank.sol";

contract PiggyBankTest is Test {
    PiggyBank bank;
    address alice = makeAddr("alice");   // honest user
    address mallory = makeAddr("mallory"); // attacker

    // setUp runs before EVERY test: build a fresh world
    function setUp() public {
        bank = new PiggyBank();
        vm.deal(alice, 10 ether);   // give alice 10 ETH
        vm.deal(mallory, 0);        // mallory starts with nothing
    }

    // CONTROL: normal use works
    function test_aliceCanDepositAndWithdrawOwnMoney() public {
        vm.prank(alice);                 // the NEXT call is made by alice
        bank.deposit{value: 5 ether}();
        assertEq(bank.balanceOf(alice), 5 ether);

        vm.prank(alice);
        bank.withdraw(alice, 5 ether);
        assertEq(alice.balance, 10 ether);
    }

    // THE ATTACK: mallory steals alice's money
    function test_malloryStealsAlicesMoney() public {
        vm.prank(alice);
        bank.deposit{value: 5 ether}();

        vm.prank(mallory);
        bank.withdraw(alice, 5 ether);   // mallory withdraws ALICE's balance

        console.log("mallory balance:", mallory.balance);
        assertEq(mallory.balance, 5 ether, "mallory should have stolen 5 ETH");
        assertEq(bank.balanceOf(alice), 0);
    }

    // AFTER THE FIX: the same attack must now revert
    function test_afterFix_malloryIsStopped() public {
        vm.prank(alice);
        bank.deposit{value: 5 ether}();

        vm.prank(mallory);
        vm.expectRevert(bytes("not your money"));
        bank.withdraw(alice, 5 ether);
    }
}

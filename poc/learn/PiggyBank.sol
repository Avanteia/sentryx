// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

// A tiny bank on purpose WITH A BUG, to practise writing a test.
contract PiggyBank {
    mapping(address => uint256) public balanceOf;

    // anyone can put ETH in for themselves
    function deposit() external payable {
        balanceOf[msg.sender] += msg.value;
    }

    // BUG: it takes money from `user`'s balance but never checks that msg.sender == user
    function withdraw(address user, uint256 amount) external {
        require(balanceOf[user] >= amount, "not enough");
        balanceOf[user] -= amount;
        (bool ok,) = msg.sender.call{value: amount}("");
        require(ok, "send failed");
    }
}

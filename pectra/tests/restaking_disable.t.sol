// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {Test} from "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {Restaking} from "../contracts/restaking_pectra.sol";

/// @dev Minimal EigenPod stub recording the calls forwarded by the Restaking contract.
contract MockEigenPod {
    address public immutable podOwner;
    address public immutable eigenPodManager;

    bool public restakingDisabled;
    address public lastWithdrawalRecipient;
    uint256 public lastWithdrawalAmount;

    constructor(address _podOwner, address _eigenPodManager) {
        podOwner = _podOwner;
        eigenPodManager = _eigenPodManager;
    }

    receive() external payable {}

    function disableRestaking() external {
        require(msg.sender == eigenPodManager, "only eigenPodManager");
        restakingDisabled = true;
    }

    function withdrawDisabledPodETH(address recipient) external {
        require(msg.sender == podOwner, "only podOwner");
        require(restakingDisabled, "restaking not disabled");
        require(recipient != address(0), "zero recipient");

        lastWithdrawalRecipient = recipient;
        lastWithdrawalAmount = address(this).balance;
        (bool ok,) = recipient.call{value: address(this).balance}("");
        require(ok, "eth transfer failed");
    }
}

/// @dev Minimal EigenPodManager stub: creates one pod per caller and forwards disablePod.
contract MockEigenPodManager {
    mapping(address => address) public pods;
    address public lastDisabledStaker;

    function createPod() external returns (address) {
        require(pods[msg.sender] == address(0), "pod exists");
        address pod = address(new MockEigenPod(msg.sender, address(this)));
        pods[msg.sender] = pod;
        return pod;
    }

    function getPod(address podOwner) external view returns (address) {
        return pods[podOwner];
    }

    function disablePod() external {
        address pod = pods[msg.sender];
        require(pod != address(0), "no pod");
        MockEigenPod(payable(pod)).disableRestaking();
        lastDisabledStaker = msg.sender;
    }
}

contract RestakingDisableTest is Test {
    Restaking internal restaking;
    MockEigenPodManager internal eigenPodManager;

    address internal operator = address(0xBEEF);
    address internal staking = address(0xCAFE);

    function setUp() public {
        eigenPodManager = new MockEigenPodManager();
        Restaking implementation = new Restaking();
        ERC1967Proxy proxy = new ERC1967Proxy(
            address(implementation),
            abi.encodeCall(Restaking.initialize, (address(eigenPodManager), address(0x1), staking, address(0x2)))
        );
        restaking = Restaking(payable(address(proxy)));
        restaking.grantRole(restaking.OPERATOR_ROLE(), operator);

        vm.deal(restaking.getPod(0), 10 ether);
    }

    function test_disablePod() public {
        address pod = restaking.getPod(0);

        vm.prank(operator);
        restaking.disablePod(0);

        assertTrue(MockEigenPod(payable(pod)).restakingDisabled());
        assertEq(eigenPodManager.lastDisabledStaker(), address(restaking.podOwners(0)));
    }

    function test_disablePod_onlyOperator() public {
        vm.prank(address(0xDEAD));
        vm.expectRevert();
        restaking.disablePod(0);
    }

    function test_withdrawDisabledPodETH() public {
        address pod = restaking.getPod(0);
        address podOwner = address(restaking.podOwners(0));
        vm.prank(operator);
        restaking.disablePod(0);

        vm.prank(operator);
        restaking.withdrawDisabledPodETH(0);

        assertEq(podOwner.balance, 10 ether);
        assertEq(MockEigenPod(payable(pod)).lastWithdrawalRecipient(), podOwner);
        assertEq(MockEigenPod(payable(pod)).lastWithdrawalAmount(), 10 ether);
        assertEq(restaking.getPendingWithdrawalAmount(), 10 ether);

        // The regular update() sweep still moves the pod owner's balance to the staking contract.
        restaking.update();
        assertEq(staking.balance, 10 ether);
        assertEq(restaking.getPendingWithdrawalAmount(), 0);
    }

    function test_withdrawDisabledPodETH_onlyOperator() public {
        vm.prank(operator);
        restaking.disablePod(0);

        vm.prank(address(0xDEAD));
        vm.expectRevert();
        restaking.withdrawDisabledPodETH(0);
    }

    function test_withdrawDisabledPodETH_revertWhenNotDisabled() public {
        vm.prank(operator);
        vm.expectRevert("restaking not disabled");
        restaking.withdrawDisabledPodETH(0);
    }
}

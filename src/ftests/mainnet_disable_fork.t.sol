// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {Test} from "forge-std/Test.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";
import {ProxyAdmin} from "@openzeppelin/contracts/proxy/transparent/ProxyAdmin.sol";
import {TransparentUpgradeableProxy} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";

import {Restaking} from "../contracts/restaking.sol";
import {IDelegationManager, IDelegationManagerTypes} from "@eigenlayer/contracts/interfaces/IDelegationManager.sol";
import {IEigenPod} from "@eigenlayer/contracts/interfaces/IEigenPod.sol";
import {IEigenPodManager} from "@eigenlayer/contracts/interfaces/IEigenPodManager.sol";
import {IStrategy} from "@eigenlayer/contracts/interfaces/IStrategy.sol";

/// Mainnet fork test for the legacy (src) Restaking contract:
/// EigenLayer v1.14.1 upgrade -> Restaking proxy upgrade -> disablePod(0) -> withdrawDisabledPodETH(0).
///
/// Pod 0 is the original EigenPod whose pod owner is the legacy Restaking contract itself.
/// At FORK_BLOCK the EigenLayer upgrade is still queued in the timelock, so the test warps to the
/// timelock-ready timestamp and executes the exact scheduled payload.
///
/// RPC_ETH=<archive rpc url> forge test --match-path ftests/mainnet_disable_fork.t.sol -vv
contract LegacyMainnetDisableForkTest is Test {
    address internal constant ADMIN = 0xAeE017052DF6Ac002647229D58B786E380B9721A;
    address internal constant PROXY_ADMIN = 0xa5F2B6AB5B38b88Ba221741b3A189999b4c889C6;
    address internal constant PROXY_ADMIN_OWNER = 0x3050620423f4dB43E1904815E898C466526387b8;
    address internal constant RESTAKING = 0x3F4eaCeb930b0Edfa78a1DFCbaE5c5494E6e9850;
    address internal constant STAKING = 0x4beFa2aA9c305238AA3E0b5D17eB20C045269E9d;
    address internal constant EIGEN_POD_MANAGER = 0x91E677b07F7AF907ec9a428aafA9fc14a0d3A338;
    address internal constant DELEGATION_MANAGER = 0x39053D51B77DC0d36036Fc1fCc8Cb819df8Ef37A;
    address internal constant TIMELOCK = 0xC06Fd4F821eaC1fF1ae8067b36342899b57BAa2d;
    address internal constant PROTOCOL_COUNCIL = 0x461854d84Ee845F905e0eCf6C288DDEEb4A9533F;
    address internal constant EXECUTOR_MULTISIG = 0x369e6F597e22EaB55fFb173C6d9cD234BD699111;
    address internal constant POD0_OWNER = 0x3F4eaCeb930b0Edfa78a1DFCbaE5c5494E6e9850;
    address internal constant POD0 = 0x926720Ae39114D0e2043b79570A1e08f00D01cCE;
    address internal constant BEACON_CHAIN_ETH_STRATEGY = 0xbeaC0eeEeeeeEEeEeEEEEeeEEeEeeeEeeEEBEaC0;

    bytes32 internal constant OPERATION_ID = 0x8f3ebad9aa235c8356eb63481fae5c2542252f19ca6be0a489ce164ceb4d524c;
    uint256 internal constant FORK_BLOCK = 26_686_065;

    /// @dev The exact `data` argument of the mainnet `timelock.schedule` tx
    /// 0x500c377f10ba5efec6b1ab82ebaf5e61473fe3ae364a9405a16f4b5cad8d40cb.
    bytes internal constant EIGEN_EXECUTOR_PAYLOAD =
        hex"6a76120200000000000000000000000040a2accbd92bca938b02010e17a5b8929b49130d00000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000140000000000000000000000000000000000000000000000000000000000000000100000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000076000000000000000000000000000000000000000000000000000000000000005e48d80ff0a00000000000000000000000000000000000000000000000000000000000000200000000000000000000000000000000000000000000000000000000000000588008b9566ada63b64d1e1dcf1418b43fd1433b724440000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000004499a88ec4000000000000000000000000948a420b8cc1d6bfd0b6087c2e7c344a2cd0bc390000000000000000000000001090578ed36e37d349780907ca8c73c02817fde800948a420b8cc1d6bfd0b6087c2e7c344a2cd0bc39000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000443ae308fa000000000000000000000000beac0eeeeeeeeeeeeeeeeeeeeeeeeeeeeeebeac00000000000000000000000000000000000000000000000000000000000000003008b9566ada63b64d1e1dcf1418b43fd1433b724440000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000004499a88ec400000000000000000000000039053d51b77dc0d36036fc1fcc8cb819df8ef37a000000000000000000000000deb0986b082612eca0fc90f0da2697d684796f1c008b9566ada63b64d1e1dcf1418b43fd1433b724440000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000004499a88ec400000000000000000000000091e677b07f7af907ec9a428aafa9fc14a0d3a338000000000000000000000000f7f7d16a098e594d01e395099c11c8ac28d668e7005a2a4f2f3c18f09179b6703e63d9edd165909073000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000243659cfe6000000000000000000000000706b6196bff23d4294e2fc5d59e4757b277a981a008b9566ada63b64d1e1dcf1418b43fd1433b724440000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000004499a88ec4000000000000000000000000619f988b4ea2f896ed068d84ce6f52550d6ace84000000000000000000000000d61a21b6d52a65d9efd5525d1d6cbde7263a39180083e9115d334d248ce39a6f36144aeab5b3456e75000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000441ffacdef000000000000000000000000619f988b4ea2f896ed068d84ce6f52550d6ace8400000000000000000000000000000000000000000000000000000000000000010027a84740fdded5b7d66d9bb6e5d1dea6eb0c012900000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000124fc434a8a000000000000000000000000000000000000000000000000000000000000008000000000000000000000000000000000000000000000000000000000000000a000000000000000000000000000000000000000000000000000000000000000c000000000000000000000000000000000000000000000000000000000000000e00000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000006312e31342e310000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000041000000000000000000000000c06fd4f821eac1ff1ae8067b36342899b57baa2d00000000000000000000000000000000000000000000000000000000000000000100000000000000000000000000000000000000000000000000000000000000";

    Restaking internal restaking;
    TimelockController internal timelock;
    IDelegationManager internal dm;
    IEigenPodManager internal epm;
    address internal podOwner;
    address internal pod;
    uint256 internal initialQueuedRoots;

    function setUp() public {
        string memory rpc = vm.envOr("RPC_ETH", string(""));
        if (bytes(rpc).length == 0) {
            vm.skip(true);
            return;
        }
        vm.createSelectFork(rpc, vm.envOr("FORK_BLOCK", FORK_BLOCK));

        // Foundry's Prague EIP-2935 support backfills block-hash history for the whole window on
        // a large `vm.roll` (thousands of RPC calls). The tested flow uses no Prague-only opcode,
        // so execute this test under Cancun to keep the fork test fast.
        VmExtended(address(vm)).setEvmVersion("cancun");

        restaking = Restaking(payable(RESTAKING));
        timelock = TimelockController(payable(TIMELOCK));
        dm = IDelegationManager(DELEGATION_MANAGER);
        epm = IEigenPodManager(EIGEN_POD_MANAGER);
        podOwner = address(restaking.podOwners(0));
        pod = restaking.getPod(0);
        initialQueuedRoots = dm.getQueuedWithdrawalRoots(podOwner).length;
    }

    function test_mainnet_legacy_pod0_eigenUpgrade_restakingUpgrade_disablePod_withdraw() public {
        _executeEigenUpgrade();
        _upgradeRestakingAndGrantOperator();
        _queueAllBeaconChainShares();
        _disablePodAfterDelay();
        _withdrawDisabledPodAndSweep();
    }

    /// @dev Execute the EigenLayer v1.14.1 upgrade that is pending in the timelock at the fork block.
    function _executeEigenUpgrade() internal {
        bytes32 opId = timelock.hashOperation(EXECUTOR_MULTISIG, 0, EIGEN_EXECUTOR_PAYLOAD, bytes32(0), bytes32(0));
        assertEq(opId, OPERATION_ID, "operation id");
        assertTrue(timelock.isOperationPending(opId), "not pending");
        assertFalse(timelock.isOperationReady(opId), "should not be ready at fork block");

        vm.warp(timelock.getTimestamp(opId) + 1);
        assertTrue(timelock.isOperationReady(opId), "not ready after warp");

        vm.prank(PROTOCOL_COUNCIL);
        timelock.execute(EXECUTOR_MULTISIG, 0, EIGEN_EXECUTOR_PAYLOAD, bytes32(0), bytes32(0));
        assertTrue(timelock.isOperationDone(opId), "eigen upgrade not executed");
    }

    /// @dev Upgrade the mainnet legacy Restaking proxy to the implementation from this repo.
    function _upgradeRestakingAndGrantOperator() internal {
        Restaking newImpl = new Restaking();
        vm.prank(PROXY_ADMIN_OWNER);
        ProxyAdmin(PROXY_ADMIN).upgrade(TransparentUpgradeableProxy(payable(RESTAKING)), address(newImpl));

        assertEq(podOwner, POD0_OWNER);
        assertEq(pod, POD0);
        assertEq(address(epm.beaconChainETHStrategy()), BEACON_CHAIN_ETH_STRATEGY);
        assertGt(epm.podOwnerDepositShares(podOwner), 0);
        assertEq(dm.getQueuedWithdrawalRoots(podOwner).length, initialQueuedRoots);

        // The test contract gets the OPERATOR_ROLE from the current admin (the mainnet multisig).
        bytes32 operatorRole = restaking.OPERATOR_ROLE();
        vm.prank(ADMIN);
        restaking.grantRole(operatorRole, address(this));
    }

    /// @dev Queue every remaining beacon-chain ETH share as the staker (podOwner), then pass the delay.
    function _queueAllBeaconChainShares() internal {
        // disablePod must revert while the staker still has EigenLayer deposit shares.
        vm.expectRevert();
        restaking.disablePod(0);

        {
            IStrategy[] memory strategies = new IStrategy[](1);
            strategies[0] = IStrategy(BEACON_CHAIN_ETH_STRATEGY);
            uint256[] memory shares = new uint256[](1);
            shares[0] = uint256(epm.podOwnerDepositShares(podOwner));

            IDelegationManagerTypes.QueuedWithdrawalParams[] memory params =
                new IDelegationManagerTypes.QueuedWithdrawalParams[](1);
            params[0] = IDelegationManagerTypes.QueuedWithdrawalParams({
                strategies: strategies, depositShares: shares, __deprecated_withdrawer: address(0)
            });

            restaking.callDelegationManager(0, abi.encodeCall(IDelegationManager.queueWithdrawals, (params)));
        }

        assertEq(epm.podOwnerDepositShares(podOwner), 0, "deposit shares not cleared");
        assertEq(dm.getQueuedWithdrawalRoots(podOwner).length, initialQueuedRoots + 1, "withdrawal not queued");

        // Some queued beacon-chain withdrawals are still slashable -> disablePod reverts.
        vm.expectRevert();
        restaking.disablePod(0);

        uint256 readyBlock = block.number + uint256(dm.minWithdrawalDelayBlocks());
        vm.roll(readyBlock + 1);
        vm.warp(block.timestamp + uint256(dm.minWithdrawalDelayBlocks()) * 12 + 1);
    }

    /// @dev Call disablePod after the delay; EigenLayer clears all queued beacon-chain withdrawals.
    function _disablePodAfterDelay() internal {
        restaking.disablePod(0);
        assertTrue(IEigenPod(pod).restakingDisabled(), "pod not disabled");
        assertEq(dm.getQueuedWithdrawalRoots(podOwner).length, 0, "queued withdrawals not cleared");
        assertEq(epm.podOwnerDepositShares(podOwner), 0);
    }

    /// @dev withdrawDisabledPodETH sends the whole pod ETH balance to podOwner (the Restaking contract),
    /// then the regular update() sweep forwards the balance to the legacy Staking contract.
    function _withdrawDisabledPodAndSweep() internal {
        uint256 podBalanceBefore = pod.balance;
        assertGt(podBalanceBefore, 0, "pod has no eth");

        uint256 restakingBalanceBefore = address(restaking).balance;
        restaking.withdrawDisabledPodETH(0);
        assertEq(address(restaking).balance, restakingBalanceBefore + podBalanceBefore, "eth not sent to podOwner");
        assertEq(pod.balance, 0, "pod not emptied");

        uint256 pendingBefore = restaking.getPendingWithdrawalAmount();
        uint256 stakingBalanceBefore = STAKING.balance;
        restaking.update();

        assertEq(address(restaking).balance, 0, "restaking balance not swept");
        assertEq(
            STAKING.balance - stakingBalanceBefore,
            pendingBefore - restaking.getPendingWithdrawalAmount(),
            "update sweep accounting mismatch"
        );
        assertGe(STAKING.balance - stakingBalanceBefore, podBalanceBefore, "staking did not receive pod eth");
    }
}

interface VmExtended {
    /// @dev Available in Foundry (Vm.vm.rs) but not yet declared in forge-std's Vm interface.
    function setEvmVersion(string calldata evm) external;
}

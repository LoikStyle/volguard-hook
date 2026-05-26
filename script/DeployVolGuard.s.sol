// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console2} from "forge-std/Script.sol";

import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {V4PoolManagerDeployer} from "hookmate/artifacts/V4PoolManager.sol";
import {PoolModifyLiquidityTest} from "@uniswap/v4-core/src/test/PoolModifyLiquidityTest.sol";
import {PoolSwapTest} from "@uniswap/v4-core/src/test/PoolSwapTest.sol";

import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {LPFeeLibrary} from "@uniswap/v4-core/src/libraries/LPFeeLibrary.sol";
import {TickMath} from "@uniswap/v4-core/src/libraries/TickMath.sol";
import {HookMiner} from "@uniswap/v4-periphery/src/utils/HookMiner.sol";

import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "@uniswap/v4-core/src/types/PoolId.sol";
import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {ModifyLiquidityParams, SwapParams} from "@uniswap/v4-core/src/types/PoolOperation.sol";

import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";

import {VolGuardHook} from "../src/VolGuardHook.sol";

/// @notice One-shot deployment of VolGuard on X Layer (mainnet 196 uses the
///         canonical Uniswap V4 PoolManager; any other chain self-deploys V4),
///         then creates a dynamic-fee pool and runs demo swaps that prove the
///         fee adapts to swap size and volatility.
/// @dev    Deployed addresses are kept in storage to avoid stack-too-deep.
contract DeployVolGuard is Script {
    using PoolIdLibrary for PoolKey;

    // Canonical Uniswap V4 PoolManager on X Layer mainnet (chainId 196).
    address constant XLAYER_MAINNET_POOL_MANAGER = 0x360E68faCcca8cA495c1B759Fd9EEe466db9FB32;
    uint160 constant SQRT_PRICE_1_1 = 79228162514264337593543950336; // 2**96

    IPoolManager manager;
    VolGuardHook hook;
    PoolModifyLiquidityTest lpRouter;
    PoolSwapTest swapRouter;
    Currency currency0;
    Currency currency1;
    PoolKey key;

    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(pk);
        console2.log("Deployer:", deployer);
        console2.log("ChainId:", block.chainid);

        vm.startBroadcast(pk);
        _setupInfra(deployer);
        _deployHook();
        _createPoolAndAddLiquidity();
        _demoSwaps();
        vm.stopBroadcast();

        _summary();
    }

    function _setupInfra(address deployer) internal {
        // PoolManager: canonical on X Layer mainnet, otherwise self-deployed.
        if (block.chainid == 196) {
            manager = IPoolManager(XLAYER_MAINNET_POOL_MANAGER);
            console2.log("Using canonical X Layer PoolManager:", address(manager));
        } else {
            // Self-deploy the canonical (pre-compiled, size-correct) PoolManager.
            manager = IPoolManager(V4PoolManagerDeployer.deploy(deployer));
            console2.log("Deployed new PoolManager:", address(manager));
        }

        // Two demo tokens we fully control (no real money needed).
        MockERC20 tokenA = new MockERC20("VolGuard Demo A", "VGA", 18);
        MockERC20 tokenB = new MockERC20("VolGuard Demo B", "VGB", 18);
        tokenA.mint(deployer, 1_000_000 ether);
        tokenB.mint(deployer, 1_000_000 ether);

        (currency0, currency1) = address(tokenA) < address(tokenB)
            ? (Currency.wrap(address(tokenA)), Currency.wrap(address(tokenB)))
            : (Currency.wrap(address(tokenB)), Currency.wrap(address(tokenA)));

        lpRouter = new PoolModifyLiquidityTest(manager);
        swapRouter = new PoolSwapTest(manager);

        MockERC20(Currency.unwrap(currency0)).approve(address(lpRouter), type(uint256).max);
        MockERC20(Currency.unwrap(currency1)).approve(address(lpRouter), type(uint256).max);
        MockERC20(Currency.unwrap(currency0)).approve(address(swapRouter), type(uint256).max);
        MockERC20(Currency.unwrap(currency1)).approve(address(swapRouter), type(uint256).max);

        console2.log("currency0:", Currency.unwrap(currency0));
        console2.log("currency1:", Currency.unwrap(currency1));
    }

    function _deployHook() internal {
        uint160 flags = uint160(Hooks.BEFORE_SWAP_FLAG);
        bytes memory constructorArgs = abi.encode(manager);
        (address hookAddress, bytes32 salt) =
            HookMiner.find(CREATE2_FACTORY, flags, type(VolGuardHook).creationCode, constructorArgs);

        hook = new VolGuardHook{salt: salt}(manager);
        require(address(hook) == hookAddress, "hook address mismatch");
        console2.log("VolGuardHook deployed:", address(hook));
    }

    function _createPoolAndAddLiquidity() internal {
        key = PoolKey(currency0, currency1, LPFeeLibrary.DYNAMIC_FEE_FLAG, 60, IHooks(hook));
        manager.initialize(key, SQRT_PRICE_1_1);
        console2.log("Pool initialized (dynamic fee). PoolId:");
        console2.logBytes32(PoolId.unwrap(key.toId()));

        lpRouter.modifyLiquidity(
            key,
            ModifyLiquidityParams({
                tickLower: TickMath.minUsableTick(60),
                tickUpper: TickMath.maxUsableTick(60),
                liquidityDelta: 100 ether,
                salt: 0
            }),
            ""
        );
        console2.log("Liquidity added.");
    }

    function _demoSwaps() internal {
        PoolSwapTest.TestSettings memory settings =
            PoolSwapTest.TestSettings({takeClaims: false, settleUsingBurn: false});
        uint160 minLimit = TickMath.MIN_SQRT_PRICE + 1;

        console2.log("--- Small swap (1e18): expect low fee ---");
        console2.log("  quoted fee (pips, 10000=1%):", hook.quoteFee(key, 1 ether));
        swapRouter.swap(key, SwapParams(true, -1 ether, minLimit), settings, "");

        console2.log("--- Large swap (60e18): expect high size fee + price move ---");
        console2.log("  quoted fee (pips, 10000=1%):", hook.quoteFee(key, 60 ether));
        swapRouter.swap(key, SwapParams(true, -60 ether, minLimit), settings, "");

        console2.log("--- Small swap again: expect elevated volatility fee ---");
        console2.log("  quoted fee (pips, 10000=1%):", hook.quoteFee(key, 1 ether));
        swapRouter.swap(key, SwapParams(true, -1 ether, minLimit), settings, "");
    }

    function _summary() internal view {
        console2.log("=== DONE ===");
        console2.log("Hook:        ", address(hook));
        console2.log("PoolManager: ", address(manager));
        console2.log("SwapRouter:  ", address(swapRouter));
        console2.log("LPRouter:    ", address(lpRouter));
        console2.log("currency0:   ", Currency.unwrap(currency0));
        console2.log("currency1:   ", Currency.unwrap(currency1));
    }
}

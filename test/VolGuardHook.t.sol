// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {Vm} from "forge-std/Vm.sol";

import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {LPFeeLibrary} from "@uniswap/v4-core/src/libraries/LPFeeLibrary.sol";
import {TickMath} from "@uniswap/v4-core/src/libraries/TickMath.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {BalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {PoolId, PoolIdLibrary} from "@uniswap/v4-core/src/types/PoolId.sol";
import {CurrencyLibrary, Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {StateLibrary} from "@uniswap/v4-core/src/libraries/StateLibrary.sol";
import {LiquidityAmounts} from "@uniswap/v4-core/test/utils/LiquidityAmounts.sol";
import {IPositionManager} from "@uniswap/v4-periphery/src/interfaces/IPositionManager.sol";
import {Constants} from "@uniswap/v4-core/test/utils/Constants.sol";

import {EasyPosm} from "./utils/libraries/EasyPosm.sol";
import {BaseTest} from "./utils/BaseTest.sol";

import {VolGuardHook} from "../src/VolGuardHook.sol";

contract VolGuardHookTest is BaseTest {
    using EasyPosm for IPositionManager;
    using PoolIdLibrary for PoolKey;
    using CurrencyLibrary for Currency;
    using StateLibrary for IPoolManager;

    // keccak256 of the FeeAdjusted event signature (PoolId is a bytes32 user value type).
    bytes32 constant FEE_ADJUSTED_TOPIC =
        keccak256("FeeAdjusted(bytes32,uint24,uint24,uint24,uint256,uint256)");

    Currency currency0;
    Currency currency1;

    PoolKey poolKey;
    PoolId poolId;

    VolGuardHook hook;

    uint256 tokenId;
    int24 tickLower;
    int24 tickUpper;

    function setUp() public {
        deployArtifactsAndLabel();
        (currency0, currency1) = deployCurrencyPair();

        // Deploy the hook to an address that encodes ONLY the beforeSwap flag.
        address flags = address(uint160(Hooks.BEFORE_SWAP_FLAG) ^ (0x4444 << 144));
        bytes memory constructorArgs = abi.encode(poolManager);
        deployCodeTo("VolGuardHook.sol:VolGuardHook", constructorArgs, flags);
        hook = VolGuardHook(flags);

        // Create a DYNAMIC-FEE pool controlled by the hook.
        poolKey = PoolKey(currency0, currency1, LPFeeLibrary.DYNAMIC_FEE_FLAG, 60, IHooks(hook));
        poolId = poolKey.toId();
        poolManager.initialize(poolKey, Constants.SQRT_PRICE_1_1);

        // Full-range liquidity.
        tickLower = TickMath.minUsableTick(poolKey.tickSpacing);
        tickUpper = TickMath.maxUsableTick(poolKey.tickSpacing);

        uint128 liquidityAmount = 1000e18;
        (uint256 amount0Expected, uint256 amount1Expected) = LiquidityAmounts.getAmountsForLiquidity(
            Constants.SQRT_PRICE_1_1,
            TickMath.getSqrtPriceAtTick(tickLower),
            TickMath.getSqrtPriceAtTick(tickUpper),
            liquidityAmount
        );

        (tokenId,) = positionManager.mint(
            poolKey,
            tickLower,
            tickUpper,
            liquidityAmount,
            amount0Expected + 1,
            amount1Expected + 1,
            address(this),
            block.timestamp,
            Constants.ZERO_BYTES
        );
    }

    /// @dev Helper struct for decoded FeeAdjusted event fields.
    struct FeeInfo {
        uint24 totalFee;
        uint24 volatilityFee;
        uint24 sizeFee;
        uint256 deviationBips;
        uint256 swapAmount;
    }

    /// @dev Perform a swap and return the fee info emitted by the hook.
    function _swapAndGetFee(uint256 amountIn, bool zeroForOne) internal returns (FeeInfo memory info) {
        vm.recordLogs();
        swapRouter.swapExactTokensForTokens({
            amountIn: amountIn,
            amountOutMin: 0,
            zeroForOne: zeroForOne,
            poolKey: poolKey,
            hookData: Constants.ZERO_BYTES,
            receiver: address(this),
            deadline: block.timestamp + 1
        });

        Vm.Log[] memory logs = vm.getRecordedLogs();
        bool found;
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].topics[0] == FEE_ADJUSTED_TOPIC && logs[i].emitter == address(hook)) {
                (info.totalFee, info.volatilityFee, info.sizeFee, info.deviationBips, info.swapAmount) =
                    abi.decode(logs[i].data, (uint24, uint24, uint24, uint256, uint256));
                found = true;
                break;
            }
        }
        require(found, "FeeAdjusted event not emitted");
    }

    // -------------------------------------------------------------------------
    // Tests
    // -------------------------------------------------------------------------

    /// @notice The pool is registered as a dynamic-fee pool.
    function test_poolIsDynamicFee() public view {
        assertTrue(LPFeeLibrary.isDynamicFee(poolKey.fee), "pool should be dynamic fee");
    }

    /// @notice A small calm swap pays roughly the base fee (plus a tiny size component).
    function test_smallSwapPaysLowFee() public {
        FeeInfo memory info = _swapAndGetFee(1e18, true);

        // First swap: no prior price, so volatility fee is zero.
        assertEq(info.volatilityFee, 0, "first swap has no volatility");
        // sizeFee for 1e18 = 1e18 * 20_000 / 50e18 = 400
        assertEq(info.sizeFee, 400, "size fee for 1e18");
        // total = BASE_FEE(500) + 0 + 400 = 900
        assertEq(info.totalFee, 900, "small swap total fee");
        // Sanity: well below the 5% cap.
        assertLt(info.totalFee, hook.MAX_FEE());
    }

    /// @notice A large swap pays a strictly higher fee than a small one (size surcharge).
    function test_largerSwapPaysHigherFee() public {
        FeeInfo memory small = _swapAndGetFee(1e18, true);
        FeeInfo memory large = _swapAndGetFee(40e18, false); // opposite direction, fresh-ish

        assertGt(large.sizeFee, small.sizeFee, "bigger swap -> bigger size fee");
        assertGt(large.totalFee, small.totalFee, "bigger swap -> bigger total fee");
    }

    /// @notice Swaps at/above the large threshold receive the maximum size surcharge.
    function test_hugeSwapHitsSizeCap() public {
        FeeInfo memory info = _swapAndGetFee(60e18, true); // >= LARGE_SWAP_THRESHOLD (50e18)
        assertEq(info.sizeFee, hook.MAX_SIZE_FEE(), "size fee capped at MAX_SIZE_FEE");
    }

    /// @notice After a large swap moves the price, the following swap sees elevated volatility fee.
    function test_volatilityRaisesFeeAfterPriceMove() public {
        // Swap 1: small, records the starting price (vol = 0).
        FeeInfo memory first = _swapAndGetFee(1e18, true);
        assertEq(first.volatilityFee, 0);

        // Swap 2: large, moves the price significantly.
        _swapAndGetFee(80e18, true);

        // Swap 3: small again. Now the reference price differs a lot from current
        // price, so the volatility component must be non-zero.
        FeeInfo memory third = _swapAndGetFee(1e18, true);
        assertGt(third.deviationBips, 0, "price should have moved");
        assertGt(third.volatilityFee, 0, "volatility fee should kick in");
    }

    /// @notice quoteFee mirrors the on-chain fee logic for off-chain previews.
    function test_quoteFeeMatchesLogic() public view {
        // Fresh pool: deviation = 0, so quote = BASE_FEE + sizeFee.
        uint24 q1 = hook.quoteFee(poolKey, 1e18);
        assertEq(q1, 900, "quote for 1e18");

        uint24 qBig = hook.quoteFee(poolKey, 100e18); // above threshold -> size cap
        assertEq(qBig, hook.BASE_FEE() + hook.MAX_SIZE_FEE(), "quote hits size cap");
    }

    /// @notice The total fee is always clamped to MAX_FEE.
    function test_feeNeverExceedsCap() public {
        FeeInfo memory info = _swapAndGetFee(60e18, true);
        assertLe(info.totalFee, hook.MAX_FEE(), "fee must respect cap");
    }
}
